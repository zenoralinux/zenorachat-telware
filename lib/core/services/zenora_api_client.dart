import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:path_provider/path_provider.dart';
import 'package:mime/mime.dart';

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
        headers: <String, String>{
          'Accept': 'application/json',
          'User-Agent': _zenoraUserAgent,
        },
      ),
    );
    dio.interceptors.add(_ZenoraCookieInterceptor(this));
  }

  static final ZenoraApiClient instance = ZenoraApiClient._();
  static final Map<String, Future<Uint8List?>> _avatarBytesCache =
      <String, Future<Uint8List?>>{};
  static final Map<String, Future<Uint8List?>> _reactionAvatarBytesCache =
      <String, Future<Uint8List?>>{};

  /// Clears in-memory avatar bytes after a profile photo mutation so Settings,
  /// chat headers and profile screens cannot continue showing stale images.
  static void invalidateAvatarCache() {
    _avatarBytesCache.clear();
    _reactionAvatarBytesCache.clear();
  }

  static const String _defaultWebBaseUrl =
      'https://miladalizadw.ir/telegram/';
  static const String _defaultApiBaseUrl =
      'https://miladalizadw.ir/telegram/api/';

  static String get _zenoraUserAgent {
    String version = '';
    if (Platform.isAndroid || Platform.isIOS) {
      final match =
          RegExp(r'\d+(?:\.\d+)?').firstMatch(Platform.operatingSystemVersion);
      version = match?.group(0) ?? '';
    }
    if (Platform.isAndroid) {
      return 'ZenoraChat Telware Android${version.isEmpty ? '' : ' $version'}';
    }
    if (Platform.isIOS) {
      return 'ZenoraChat Telware iPhone${version.isEmpty ? '' : ' $version'}';
    }
    return 'ZenoraChat Telware ${Platform.operatingSystem}';
  }

  late final Dio dio;
  Map<String, String> _cookies = <String, String>{};
  bool _cookiesLoaded = false;
  bool _clearSessionPending = false;
  bool _pendingCookieWrite = false;

  Box<String> get _sessionBox => Hive.box<String>('zenora-session');

  String get webBaseUrl {
    final configured = dotenv.env['ZENORA_WEB_URL'] ?? _defaultWebBaseUrl;
    return configured.endsWith('/') ? configured : '$configured/';
  }

  String get apiBaseUrl {
    final configured = dotenv.env['ZENORA_API_URL'] ?? _defaultApiBaseUrl;
    return configured.endsWith('/') ? configured : '$configured/';
  }

  /// Cookie-authenticated Zenora requests must stay on the same origin as
  /// both configured application URLs. This prevents a future absolute Dio
  /// request from receiving the persisted PHP session cookie on another host.
  bool _isTrustedZenoraUri(Uri uri) {
    final apiUri = Uri.tryParse(apiBaseUrl);
    final webUri = Uri.tryParse(webBaseUrl);
    return uri.hasScheme &&
        apiUri != null &&
        webUri != null &&
        apiUri.hasAuthority &&
        webUri.hasAuthority &&
        uri.origin == apiUri.origin &&
        apiUri.origin == webUri.origin;
  }

  String get sessionToken =>
      _cookies['PHPSESSID'] ?? _cookies['zenorachat_auth'] ?? '';

  bool get hasAuthenticatedCookie =>
      (_cookies['zenorachat_auth'] ?? '').isNotEmpty;

  Future<void> _ensureCookiesLoaded() async {
    if (_cookiesLoaded || !Hive.isBoxOpen('zenora-session')) return;
    try {
      if (_clearSessionPending) {
        await _sessionBox.delete('cookies');
        await _sessionBox.delete('csrf');
        _clearSessionPending = false;
      }
      if (_pendingCookieWrite) {
        await _sessionBox.put('cookies', jsonEncode(_cookies));
        _pendingCookieWrite = false;
      } else {
        final raw = _sessionBox.get('cookies');
        if (raw != null && raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            _cookies = decoded.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            );
          }
        }
      }
      _cookiesLoaded = true;
    } catch (error) {
      debugPrint('Zenora cookie restore failed: $error');
      _cookiesLoaded = false;
    }
  }

  String _cookieHeader() => _cookies.entries
      .map((entry) => '${entry.key}=${entry.value}')
      .join('; ');

  Future<void> _captureCookies(
    List<String> setCookieHeaders, {
    required Uri sourceUri,
  }) async {
    if (!_isTrustedZenoraUri(sourceUri)) return;
    await _ensureCookiesLoaded();
    var changed = false;

    for (final header in setCookieHeaders) {
      final firstPart = header.split(';').first.trim();
      final separator = firstPart.indexOf('=');
      if (separator <= 0) continue;

      final name = firstPart.substring(0, separator).trim();
      final value = firstPart.substring(separator + 1).trim();
      if (name.isEmpty) continue;

      final maxAgeMatch = RegExp(
        r'(?:^|;)[ \t]*max-age[ \t]*=[ \t]*(-?\d+)',
        caseSensitive: false,
      ).firstMatch(header);
      final maxAge = maxAgeMatch == null
          ? null
          : int.tryParse(maxAgeMatch.group(1) ?? '');
      final shouldDelete = value.isEmpty || (maxAge != null && maxAge <= 0);
      if (shouldDelete) {
        changed = _cookies.remove(name) != null || changed;
      } else {
        _cookies[name] = value;
        changed = true;
      }
    }

    if (changed) {
      if (Hive.isBoxOpen('zenora-session')) {
        await _sessionBox.put('cookies', jsonEncode(_cookies));
        _pendingCookieWrite = false;
      } else {
        _pendingCookieWrite = true;
      }
    }
  }

  Future<void> _saveCsrf(String token) async {
    if (token.isEmpty || !Hive.isBoxOpen('zenora-session')) return;
    await _sessionBox.put('csrf', token);
  }

  Future<String> _getSavedCsrf() async {
    if (!Hive.isBoxOpen('zenora-session')) return '';
    return _sessionBox.get('csrf') ?? '';
  }

  /// Returns a valid token for cookie-authenticated POST endpoints.
  /// If the login token was not persisted, obtain it from the current PHP session.
  Future<String> getCsrfToken({bool forceRefresh = false}) async {
    var csrf = await _getSavedCsrf();
    if (csrf.isNotEmpty && !forceRefresh) return csrf;

    final response = await dio.get('csrf_token.php');
    final payload = _asStringMap(response.data);
    csrf = (payload['csrf'] ?? '').toString();
    if (payload['ok'] != true || csrf.isEmpty) {
      throw ZenoraApiException(
        (payload['error'] ?? 'CSRF_TOKEN_UNAVAILABLE').toString(),
        response.statusCode ?? 401,
      );
    }
    await _saveCsrf(csrf);
    return csrf;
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

  /// Converts stored profile avatar paths and API-returned avatar URLs into
  /// the authenticated Zenora thumbnail endpoint.
  String avatarThumbnailUrl(dynamic rawAvatarPath) {
    final raw = (rawAvatarPath ?? '').toString().trim();
    if (raw.isEmpty) return '';
    final resolved = resolvePublicUrl(raw);
    final uri = Uri.tryParse(resolved);
    final webUri = Uri.parse(webBaseUrl);
    if (uri == null || !uri.hasScheme || uri.origin != webUri.origin) return '';

    final filenameFromQuery =
        uri.queryParameters['file'] ?? uri.queryParameters['path'] ?? '';
    final filenameFromPath =
        uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    final filename = (filenameFromQuery.isNotEmpty
            ? filenameFromQuery
            : filenameFromPath)
        .split('/')
        .last
        .trim();
    final safeMatch =
        RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,179}').matchAsPrefix(filename);
    final hashedMatch =
        RegExp(r'^[a-fA-F0-9]{32}').matchAsPrefix(filename);
    final safeFilename = safeMatch != null && safeMatch.group(0) == filename;
    final hashedFilename = hashedMatch != null && hashedMatch.group(0) == filename;
    if (filename.isEmpty || filename.contains('..') ||
        (!safeFilename && !hashedFilename)) return '';

    final extension = filename.contains('.')
        ? filename.substring(filename.lastIndexOf('.') + 1).toLowerCase()
        : '';
    const allowedExtensions = <String>{
      'jpg', 'jpeg', 'png', 'gif', 'webp', 'avif', 'bmp',
      'heic', 'heif', 'tif', 'tiff',
    };
    if (extension.isNotEmpty && !allowedExtensions.contains(extension)) return '';
    if (extension.isEmpty && filename.length != 32) return '';

    final endpoint = Uri.parse(apiBaseUrl).resolve('avatar_thumbnail.php');
    return endpoint.replace(
      queryParameters: <String, String>{'file': filename, 'v': '4'},
    ).toString();
  }

  /// Downloads a protected avatar through the shared PHP-cookie session.
  /// Concurrent rows share one future and successful images stay in memory.
  Future<Uint8List?> downloadAvatarBytes(dynamic rawAvatarPath) {
    final url = avatarThumbnailUrl(rawAvatarPath);
    if (url.isEmpty) return Future<Uint8List?>.value(null);
    final cached = _avatarBytesCache[url];
    if (cached != null) return cached;
    final pending = _loadAvatarBytes(url);
    _avatarBytesCache[url] = pending;
    while (_avatarBytesCache.length > 256) {
      _avatarBytesCache.remove(_avatarBytesCache.keys.first);
    }
    return pending;
  }

  Future<Uint8List?> _loadAvatarBytes(String url) async {
    try {
      final bytes = await downloadProtectedBytes(url);
      if (bytes == null) _avatarBytesCache.remove(url);
      return bytes;
    } catch (_) {
      _avatarBytesCache.remove(url);
      rethrow;
    }
  }

  /// Validates and preserves the server-provided 48px reaction-thumbnail URL.
  /// Unlike normal avatar paths, this URL already includes size=reaction and
  /// must not be rebuilt through avatarThumbnailUrl(), which would drop it.
  String reactionAvatarUrl(dynamic rawAvatarUrl) {
    final raw = (rawAvatarUrl ?? '').toString().trim();
    if (raw.isEmpty) return '';
    final resolved = resolvePublicUrl(raw);
    final uri = Uri.tryParse(resolved);
    if (uri == null ||
        !uri.hasScheme ||
        !_isTrustedZenoraUri(uri) ||
        !uri.path.endsWith('/avatar_thumbnail.php') ||
        (uri.queryParameters['file'] ?? '').trim().isEmpty ||
        uri.queryParameters['size'] != 'reaction') {
      return '';
    }
    return uri.toString();
  }

  /// Downloads a reaction thumbnail with the persisted PHP session cookie.
  /// Repeated chips and detail rows share the same in-flight/cached bytes.
  Future<Uint8List?> downloadReactionAvatarBytes(dynamic rawAvatarUrl) {
    final url = reactionAvatarUrl(rawAvatarUrl);
    if (url.isEmpty) return Future<Uint8List?>.value(null);

    final cached = _reactionAvatarBytesCache[url];
    if (cached != null) return cached;

    final pending = _loadReactionAvatarBytes(url);
    _reactionAvatarBytesCache[url] = pending;
    while (_reactionAvatarBytesCache.length > 256) {
      _reactionAvatarBytesCache.remove(_reactionAvatarBytesCache.keys.first);
    }
    return pending;
  }

  Future<Uint8List?> _loadReactionAvatarBytes(String url) async {
    try {
      final bytes = await downloadProtectedBytes(url);
      if (bytes == null) _reactionAvatarBytesCache.remove(url);
      return bytes;
    } catch (error) {
      _reactionAvatarBytesCache.remove(url);
      debugPrint('Zenora reaction avatar download failed: $error');
      return null;
    }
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

  /// Resolve an upload public URL returned by media_timeline.php to the
  /// authenticated protected download endpoint. Only same-origin upload URLs
  /// beneath the configured web base are accepted.
  String mediaDownloadUrlFromPublicUrl(dynamic publicUrl) {
    final resolved = resolvePublicUrl(publicUrl);
    final uri = Uri.tryParse(resolved);
    final webUri = Uri.parse(webBaseUrl);
    if (uri == null || !uri.hasScheme || uri.origin != webUri.origin) return '';
    final segments = uri.pathSegments;
    final webSegments = webUri.pathSegments.where((part) => part.isNotEmpty).toList();
    if (segments.length <= webSegments.length) return '';
    for (var index = 0; index < webSegments.length; index++) {
      if (segments[index] != webSegments[index]) return '';
    }
    final uploadIndex = segments.lastIndexOf('uploads');
    if (uploadIndex < webSegments.length || uploadIndex + 1 >= segments.length) return '';
    return mediaDownloadUrl(segments.skip(uploadIndex + 1).join('/'));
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
  Future<Map<String, dynamic>> fetchChannelPostComments({
    required int channelRoomId,
    required int channelMessageId,
    int limit = 1,
    int beforeId = 0,
  }) async {
    if (channelRoomId <= 0 || channelMessageId <= 0 || beforeId < 0) {
      throw const ZenoraApiException('Invalid channel discussion request.', 422);
    }
    final response = await dio.get(
      'channel_post_comments.php',
      queryParameters: <String, dynamic>{
        'channel_room_id': channelRoomId,
        'channel_message_id': channelMessageId,
        'limit': limit.clamp(1, 50).toInt(),
        if (beforeId > 0) 'before_id': beforeId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['thread'] is! Map || payload['summary'] is! Map) {
      final error = (payload['error'] ?? 'CHANNEL_POST_COMMENTS_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchMessages({
    required int roomId,
    int limit = 80,
    int? beforeMessageId,
    int? afterMessageId,
    int? aroundMessageId,
    bool includeEdits = false,
    bool includeDeleted = false,
    int? syncAfterSeconds,
    int? fromMessageId,
    int? toMessageId,
    int? threadRootId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final cursorCount = <int?>[
      beforeMessageId,
      afterMessageId,
      aroundMessageId,
    ].where((value) => value != null).length;
    if (cursorCount > 1 || (aroundMessageId != null && aroundMessageId <= 0)) {
      throw const ZenoraApiException('History cursors cannot be combined.', 422);
    }
    if (threadRootId != null && threadRootId <= 0) {
      throw const ZenoraApiException('Invalid discussion thread root.', 422);
    }
    if (syncAfterSeconds != null && syncAfterSeconds < 0) {
      throw const ZenoraApiException('Invalid message sync watermark.', 422);
    }
    if ((fromMessageId != null && fromMessageId < 0) ||
        (toMessageId != null && toMessageId < 0)) {
      throw const ZenoraApiException('Invalid message sync range.', 422);
    }

    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': limit.clamp(1, 200).toInt(),
        if (beforeMessageId != null) 'cursor': beforeMessageId,
        if (afterMessageId != null) 'after_id': afterMessageId,
        if (aroundMessageId != null) 'around_id': aroundMessageId,
        if (includeEdits) 'include_edits': 1,
        if (includeDeleted) 'include_deleted': 1,
        if (syncAfterSeconds != null) 'sync_after': syncAfterSeconds,
        if (fromMessageId != null) 'from_id': fromMessageId,
        if (toMessageId != null) 'to_id': toMessageId,
        if (threadRootId != null) 'thread_root_id': threadRootId,
      },
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['messages'] is! List) {
      final error = (payload['error'] ?? 'MESSAGE_HISTORY_FETCH_FAILED').toString();
      throw ZenoraApiException(error, response.statusCode ?? 502);
    }
    return payload;
  }


  String _newZenoraUploadToken() => List<String>.generate(
        16,
        (_) => math.Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
      ).join();

  Options _zenoraCsrfFormOptions(String csrf) => Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      );

  Future<void> _closeZenoraChunkSession(String token, String csrf, String operation) async {
    if (token.isEmpty) return;
    await dio.post(
      'upload_chunk.php',
      data: FormData.fromMap(<String, dynamic>{'op': operation, 'token': token}),
      options: _zenoraCsrfFormOptions(csrf),
    );
  }

  /// Uploads one media file using the same authenticated chunk protocol as the web client.
  /// The returned upload row is still unlinked until message_send.php or the album staging API
  /// attaches it to a message.
  Future<Map<String, dynamic>> _uploadZenoraChunkedMedia({
    required int roomId,
    required File file,
    required String token,
    required String csrf,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onProgress,
    String mediaKind = '',
  }) async {
    final fileSize = await file.length();
    if (roomId <= 0 || fileSize <= 0) {
      throw const ZenoraApiException('A conversation and non-empty media file are required.', 422);
    }
    final rawName = file.uri.pathSegments.isNotEmpty ? file.uri.pathSegments.last : '';
    final fileName = rawName.isEmpty ? 'photo.jpg' : rawName;
    final fileType = lookupMimeType(file.path) ?? 'application/octet-stream';
    var uploadSessionCreated = false;
    final options = _zenoraCsrfFormOptions(csrf);

    try {
      final initResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{
          'op': 'init',
          'token': token,
          'room_id': roomId,
          'file_name': fileName,
          'file_type': fileType,
          'file_size': fileSize,
          if (mediaKind.trim().isNotEmpty) 'media_kind': mediaKind.trim(),
        }),
        options: options,
        cancelToken: cancelToken,
      );
      final init = _asStringMap(initResponse.data);
      if (init['ok'] != true) {
        throw ZenoraApiException(
          (init['error'] ?? 'MEDIA_UPLOAD_INIT_FAILED').toString(),
          initResponse.statusCode ?? 502,
        );
      }
      uploadSessionCreated = true;
      final chunkSize = int.tryParse((init['chunk_size'] ?? '').toString()) ?? 0;
      final chunkCount = int.tryParse((init['chunk_count'] ?? '').toString()) ?? 0;
      if (chunkSize <= 0 || chunkCount <= 0 || chunkCount > 4096) {
        throw const ZenoraApiException('Zenora returned invalid upload chunk limits.', 502);
      }

      var uploadedBytes = 0;
      for (var index = 0; index < chunkCount; index++) {
        final start = index * chunkSize;
        final chunkLength = math.min(chunkSize, fileSize - start).toInt();
        if (chunkLength <= 0) {
          throw const ZenoraApiException('Invalid media chunk length.', 422);
        }
        final multipartChunk = MultipartFile.fromStream(
          () => file.openRead(start, start + chunkLength),
          chunkLength,
          filename: '$fileName.part-$index',
        );
        final chunkResponse = await dio.post(
          'upload_chunk.php',
          data: FormData.fromMap(<String, dynamic>{
            'op': 'chunk',
            'token': token,
            'chunk_index': index,
            'chunk': multipartChunk,
          }),
          options: options,
          cancelToken: cancelToken,
          onSendProgress: (sent, _) {
            final current = math.min(sent, chunkLength).toInt();
            onProgress?.call((uploadedBytes + current).clamp(0, fileSize).toInt(), fileSize);
          },
        );
        final chunk = _asStringMap(chunkResponse.data);
        if (chunk['ok'] != true ||
            (int.tryParse((chunk['chunk_index'] ?? '-1').toString()) ?? -1) != index) {
          throw ZenoraApiException(
            (chunk['error'] ?? 'MEDIA_UPLOAD_CHUNK_FAILED').toString(),
            chunkResponse.statusCode ?? 502,
          );
        }
        uploadedBytes += chunkLength;
        onProgress?.call(uploadedBytes, fileSize);
      }

      final finishResponse = await dio.post(
        'upload_chunk.php',
        data: FormData.fromMap(<String, dynamic>{'op': 'finish', 'token': token}),
        options: options,
        cancelToken: cancelToken,
      );
      final finish = _asStringMap(finishResponse.data);
      final uploadId = int.tryParse((finish['upload_id'] ?? '').toString()) ?? 0;
      if (finish['ok'] != true || uploadId <= 0) {
        throw ZenoraApiException(
          (finish['error'] ?? 'MEDIA_UPLOAD_FINISH_FAILED').toString(),
          finishResponse.statusCode ?? 502,
        );
      }
      return <String, dynamic>{
        'upload_id': uploadId,
        'token': token,
        'mime': (finish['mime'] ?? fileType).toString(),
        'size_bytes': int.tryParse((finish['size_bytes'] ?? fileSize).toString()) ?? fileSize,
        'original_name': (finish['original_name'] ?? fileName).toString(),
      };
    } catch (_) {
      if (uploadSessionCreated) {
        try {
          await _closeZenoraChunkSession(token, csrf, 'cancel');
        } catch (_) {
          // Keep the original upload error.
        }
      }
      rethrow;
    }
  }

  bool _isStableZenoraClientId(String value) {
    if (value.length < 8 || value.length > 64) return false;
    return value.runes.every((rune) {
      return (rune >= 48 && rune <= 57) ||
          (rune >= 65 && rune <= 90) ||
          (rune >= 97 && rune <= 122) ||
          rune == 46 || rune == 95 || rune == 58 || rune == 45;
    });
  }

  /// Sends a still photo through Zenora's authenticated chunk upload and
  /// idempotent message endpoint.
  Future<Map<String, dynamic>> sendPhotoMessage({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int replyToId = 0,
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if ((channelThreadChannelRoomId > 0) != (channelThreadChannelMessageId > 0)) {
      throw const ZenoraApiException('Incomplete channel discussion context.', 422);
    }
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and photo file are required.', 422);
    }
    if (!_isStableZenoraClientId(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable photo operation ID is required.', 422);
    }

    final file = File(filePath);
    if (!await file.exists()) {
      throw const ZenoraApiException('The selected photo no longer exists.', 404);
    }
    final mime = (lookupMimeType(file.path) ?? '').toLowerCase();
    if (!mime.startsWith('image/') || mime == 'image/gif') {
      throw const ZenoraApiException('Only still photos can use the photo message route.', 422);
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }

    final token = _newZenoraUploadToken();
    final uploaded = await _uploadZenoraChunkedMedia(
      roomId: roomId,
      file: file,
      token: token,
      csrf: csrf,
      cancelToken: cancelToken,
      onProgress: onUploadProgress,
      mediaKind: 'photo',
    );

    try {
      final response = await dio.post(
        'message_send.php',
        data: FormData.fromMap(<String, dynamic>{
          'room_id': roomId,
          'body': caption,
          'reply_to_id': replyToId,
          // message_send.php only accepts client_message_id for text messages.
          'upload_id': uploaded['upload_id'],
          'media_kind': 'photo',
          if (channelThreadChannelRoomId > 0) 'channel_thread_channel_room_id': channelThreadChannelRoomId,
          if (channelThreadChannelMessageId > 0) 'channel_thread_channel_message_id': channelThreadChannelMessageId,
        }),
        options: _zenoraCsrfFormOptions(csrf),
        cancelToken: cancelToken,
      );

      final payload = _asStringMap(response.data);
      final message = payload['message'];
      if (payload['ok'] != true || message is! Map) {
        throw ZenoraApiException(
          (payload['error'] ?? 'PHOTO_SEND_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }

      // cancel is also safe after an ACK replay: the server removes the upload
      // only if no message or album attachment currently references it.
      try {
        await _closeZenoraChunkSession(token, csrf, 'cancel');
      } catch (_) {
        // A committed message must not be reported as failed on cleanup errors.
      }
      return payload;
    } catch (_) {
      try {
        await _closeZenoraChunkSession(token, csrf, 'cancel');
      } catch (_) {}
      rethrow;
    }
  }


  /// Sends an ordinary video through the authenticated chunk-upload API.
  /// The message id is idempotent so retries after a lost ACK cannot duplicate it.
  Future<Map<String, dynamic>> sendVideoMessage({
    required int roomId,
    required String filePath,
    required String clientMessageId,
    String caption = '',
    int durationSeconds = 0,
    int replyToId = 0,
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if ((channelThreadChannelRoomId > 0) != (channelThreadChannelMessageId > 0)) {
      throw const ZenoraApiException('Incomplete channel discussion context.', 422);
    }
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and video file are required.', 422);
    }
    if (!_isStableZenoraClientId(clientMessageId.trim())) {
      throw const ZenoraApiException('A stable video operation ID is required.', 422);
    }
    final file = File(filePath);
    if (!await file.exists() || await file.length() <= 0) {
      throw const ZenoraApiException('The selected video is missing or empty.', 404);
    }
    final mime = (lookupMimeType(file.path) ?? '').toLowerCase();
    if (!mime.startsWith('video/')) {
      throw const ZenoraApiException('Only video files can use the video message route.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final token = _newZenoraUploadToken();
    final uploaded = await _uploadZenoraChunkedMedia(
      roomId: roomId,
      file: file,
      token: token,
      csrf: csrf,
      cancelToken: cancelToken,
      onProgress: onUploadProgress,
      mediaKind: 'video',
    );
    try {
      final response = await dio.post(
        'message_send.php',
        data: FormData.fromMap(<String, dynamic>{
          'room_id': roomId,
          'body': caption,
          'reply_to_id': replyToId,
          'upload_id': uploaded['upload_id'],
          'media_kind': 'video',
          'media_duration': durationSeconds.clamp(0, 86400),
          if (channelThreadChannelRoomId > 0) 'channel_thread_channel_room_id': channelThreadChannelRoomId,
          if (channelThreadChannelMessageId > 0) 'channel_thread_channel_message_id': channelThreadChannelMessageId,
        }),
        options: _zenoraCsrfFormOptions(csrf),
        cancelToken: cancelToken,
      );
      final payload = _asStringMap(response.data);
      if (payload['ok'] != true || payload['message'] is! Map) {
        throw ZenoraApiException(
          (payload['error'] ?? 'VIDEO_SEND_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      try { await _closeZenoraChunkSession(token, csrf, 'consume'); } catch (_) {}
      return payload;
    } catch (_) {
      try { await _closeZenoraChunkSession(token, csrf, 'cancel'); } catch (_) {}
      rethrow;
    }
  }

  /// Sends an animated GIF as a standalone comment. The current PHP contract
  /// accepts GIF uploads through gif_upload_id and does not allow captions.
  Future<Map<String, dynamic>> sendGifMessage({
    required int roomId,
    required String filePath,
    int replyToId = 0,
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if ((channelThreadChannelRoomId > 0) != (channelThreadChannelMessageId > 0)) {
      throw const ZenoraApiException('Incomplete channel discussion context.', 422);
    }
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and GIF file are required.', 422);
    }
    final file = File(filePath);
    if (!await file.exists() || await file.length() <= 0) {
      throw const ZenoraApiException('The selected GIF is missing or empty.', 404);
    }
    final mime = (lookupMimeType(file.path) ?? '').toLowerCase();
    if (mime != 'image/gif') {
      throw const ZenoraApiException('Only animated GIF files can use the GIF message route.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final token = _newZenoraUploadToken();
    final uploaded = await _uploadZenoraChunkedMedia(
      roomId: roomId,
      file: file,
      token: token,
      csrf: csrf,
      cancelToken: cancelToken,
      onProgress: onUploadProgress,
      mediaKind: 'gif',
    );
    try {
      final response = await dio.post(
        'message_send.php',
        data: FormData.fromMap(<String, dynamic>{
          'room_id': roomId,
          'body': '',
          'reply_to_id': replyToId,
          'gif_upload_id': uploaded['upload_id'],
          if (channelThreadChannelRoomId > 0) 'channel_thread_channel_room_id': channelThreadChannelRoomId,
          if (channelThreadChannelMessageId > 0) 'channel_thread_channel_message_id': channelThreadChannelMessageId,
        }),
        options: _zenoraCsrfFormOptions(csrf),
        cancelToken: cancelToken,
      );
      final payload = _asStringMap(response.data);
      if (payload['ok'] != true || payload['message'] is! Map) {
        throw ZenoraApiException(
          (payload['error'] ?? 'GIF_SEND_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      try { await _closeZenoraChunkSession(token, csrf, 'consume'); } catch (_) {}
      return payload;
    } catch (_) {
      try { await _closeZenoraChunkSession(token, csrf, 'cancel'); } catch (_) {}
      rethrow;
    }
  }

  /// Sends a generic document through the authenticated chunk-upload API and
  /// attaches it to the mapped channel discussion root when requested.
  Future<Map<String, dynamic>> sendDocumentMessage({
    required int roomId,
    required String filePath,
    String caption = '',
    int replyToId = 0,
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if ((channelThreadChannelRoomId > 0) != (channelThreadChannelMessageId > 0)) {
      throw const ZenoraApiException('Incomplete channel discussion context.', 422);
    }
    if (roomId <= 0 || filePath.trim().isEmpty) {
      throw const ZenoraApiException('A conversation and document file are required.', 422);
    }
    final file = File(filePath);
    if (!await file.exists() || await file.length() <= 0) {
      throw const ZenoraApiException('The selected document is missing or empty.', 404);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final token = _newZenoraUploadToken();
    final uploaded = await _uploadZenoraChunkedMedia(
      roomId: roomId,
      file: file,
      token: token,
      csrf: csrf,
      cancelToken: cancelToken,
      onProgress: onUploadProgress,
      mediaKind: 'document',
    );
    try {
      final response = await dio.post(
        'message_send.php',
        data: FormData.fromMap(<String, dynamic>{
          'room_id': roomId,
          'body': caption,
          'reply_to_id': replyToId,
          'upload_id': uploaded['upload_id'],
          'media_kind': 'document',
          if (channelThreadChannelRoomId > 0) 'channel_thread_channel_room_id': channelThreadChannelRoomId,
          if (channelThreadChannelMessageId > 0) 'channel_thread_channel_message_id': channelThreadChannelMessageId,
        }),
        options: _zenoraCsrfFormOptions(csrf),
        cancelToken: cancelToken,
      );
      final payload = _asStringMap(response.data);
      if (payload['ok'] != true || payload['message'] is! Map) {
        throw ZenoraApiException(
          (payload['error'] ?? 'DOCUMENT_SEND_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      try { await _closeZenoraChunkSession(token, csrf, 'consume'); } catch (_) {}
      return payload;
    } catch (_) {
      try { await _closeZenoraChunkSession(token, csrf, 'cancel'); } catch (_) {}
      rethrow;
    }
  }

  /// Publishes 2–10 ordered photos/videos as one mixed-media album message.
  Future<Map<String, dynamic>> sendPhotoAlbum({
    required int roomId,
    required List<String> filePaths,
    String caption = '',
    int replyToId = 0,
    List<int> durationsSeconds = const <int>[],
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if (roomId <= 0 || filePaths.length < 2 || filePaths.length > 10) {
      throw const ZenoraApiException('A media album must contain between 2 and 10 items.', 422);
    }
    final files = filePaths.map((path) => File(path)).toList();
    final mediaKinds = <String>[];
    var totalBytes = 0;
    for (final file in files) {
      if (!await file.exists()) {
        throw const ZenoraApiException('One of the selected album media files is missing.', 404);
      }
      final mime = (lookupMimeType(file.path) ?? '').toLowerCase();
      if (mime == 'image/gif' ||
          !(mime.startsWith('image/') || mime.startsWith('video/'))) {
        throw const ZenoraApiException('Albums support still photos and videos only.', 422);
      }
      mediaKinds.add(mime.startsWith('video/') ? 'video' : 'photo');
      final size = await file.length();
      if (size <= 0) {
        throw const ZenoraApiException('An album photo is empty.', 422);
      }
      totalBytes += size;
    }

    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final options = _zenoraCsrfFormOptions(csrf);
    final itemIds = List<String>.generate(files.length, (_) => _newZenoraUploadToken());
    final items = <Map<String, dynamic>>[];

    for (var index = 0; index < files.length; index++) {
      items.add(<String, dynamic>{
        'item_id': itemIds[index],
        'mime': lookupMimeType(files[index].path) ?? 'application/octet-stream',
        'size': await files[index].length(),
      });
    }

    final batchResponse = await dio.post(
      'album_upload_batch_create.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': caption,
        'reply_to_id': replyToId,
        'items': jsonEncode(items),
      }),
      options: options,
      cancelToken: cancelToken,
    );
    final batchPayload = _asStringMap(batchResponse.data);
    final batchId = (batchPayload['batch_id'] ?? '').toString();
    if (batchPayload['ok'] != true || batchId.isEmpty) {
      throw ZenoraApiException(
        (batchPayload['error'] ?? 'ALBUM_BATCH_CREATE_FAILED').toString(),
        batchResponse.statusCode ?? 502,
      );
    }

    final activeTokens = <String>[];
    var uploadedTotal = 0;
    try {
      for (var index = 0; index < files.length; index++) {
        final uploadToken = _newZenoraUploadToken();
        activeTokens.add(uploadToken);

        final file = files[index];
        final uploaded = await _uploadZenoraChunkedMedia(
          roomId: roomId,
          file: file,
          token: uploadToken,
          csrf: csrf,
          cancelToken: cancelToken,
          onProgress: (sent, _) {
            onUploadProgress?.call(uploadedTotal + sent, totalBytes);
          },
          mediaKind: mediaKinds[index],
        );

        final stageResponse = await dio.post(
          'message_send_album.php',
          data: FormData.fromMap(<String, dynamic>{
            'room_id': roomId,
            'body': '',
            'stage_only': '1',
            'batch_id': batchId,
            'batch_item_id': itemIds[index],
            'expected_count': '1',
            'staged_upload_id': uploaded['upload_id'],
            'media_durations[0]': index < durationsSeconds.length
                ? durationsSeconds[index].clamp(0, 3600)
                : 0,
          }),
          options: options,
          cancelToken: cancelToken,
        );
        final stage = _asStringMap(stageResponse.data);
        if (stage['ok'] != true || stage['staged'] != true) {
          throw ZenoraApiException(
            (stage['error'] ?? 'ALBUM_ITEM_STAGE_FAILED').toString(),
            stageResponse.statusCode ?? 502,
          );
        }

        try {
          await _closeZenoraChunkSession(uploadToken, csrf, 'consume');
        } catch (_) {}
        activeTokens.remove(uploadToken);
        uploadedTotal += await file.length();
        onUploadProgress?.call(uploadedTotal, totalBytes);
      }

      final finalizeResponse = await dio.post(
        'album_upload_batch_finalize.php',
        data: FormData.fromMap(<String, dynamic>{'batch_id': batchId}),
        options: options,
        cancelToken: cancelToken,
      );
      final finalized = _asStringMap(finalizeResponse.data);
      final messageId = int.tryParse((finalized['id'] ?? '').toString()) ?? 0;
      final mediaItems = finalized['media_items'];
      if (finalized['ok'] != true ||
          messageId <= 0 ||
          mediaItems is! List ||
          mediaItems.length != files.length) {
        throw ZenoraApiException(
          (finalized['error'] ?? 'ALBUM_BATCH_FINALIZE_FAILED').toString(),
          finalizeResponse.statusCode ?? 502,
        );
      }
      return finalized;
    } catch (_) {
      for (final uploadToken in activeTokens) {
        try {
          await _closeZenoraChunkSession(uploadToken, csrf, 'cancel');
        } catch (_) {}
      }
      try {
        await dio.post(
          'album_upload_batch_cancel.php',
          data: FormData.fromMap(<String, dynamic>{'batch_id': batchId}),
          options: options,
        );
      } catch (_) {}
      rethrow;
    }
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
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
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
        // message_send.php rejects client_message_id for non-text media.
        'media_kind': 'video_note',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
        if (channelThreadChannelRoomId > 0) 'channel_thread_channel_room_id': channelThreadChannelRoomId,
        if (channelThreadChannelMessageId > 0) 'channel_thread_channel_message_id': channelThreadChannelMessageId,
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
    bool isMusic = false,
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
    if ((channelThreadChannelRoomId > 0) != (channelThreadChannelMessageId > 0)) {
      throw const ZenoraApiException('Incomplete channel discussion context.', 422);
    }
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
          'media_kind': isMusic ? 'music' : 'voice',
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
        'media_kind': isMusic ? 'music' : 'voice',
        if (isMusic) 'music_message': '1',
        if (!isMusic) 'voice_message': '1',
        'media_duration': durationSeconds.clamp(0, 86400),
        'reply_to_id': replyToId,
        if (channelThreadChannelRoomId > 0) 'channel_thread_channel_room_id': channelThreadChannelRoomId,
        if (channelThreadChannelMessageId > 0) 'channel_thread_channel_message_id': channelThreadChannelMessageId,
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

  /// Forwards one existing server message. The backend copies canonical
  /// content and media and stores the original source metadata.
  Future<Map<String, dynamic>> forwardMessage({
    required int messageId,
    required int targetRoomId,
  }) async {
    if (messageId <= 0 || targetRoomId <= 0) {
      throw const ZenoraApiException('INVALID_FORWARD_REQUEST', 422);
    }
    final csrf = await getCsrfToken();
    final response = await dio.post(
      'message_forward.php',
      data: FormData.fromMap(<String, dynamic>{
        'message_id': messageId,
        'target_room_id': targetRoomId,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    final forwardedId = int.tryParse((payload['id'] ?? '').toString()) ?? 0;
    if (payload['ok'] != true || forwardedId <= 0) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_FORWARD_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Forwards up to 50 source messages in their original order. Files and
  /// attachments remain server-side; this client never downloads or re-uploads them.
  Future<Map<String, dynamic>> forwardMessages({
    required int sourceRoomId,
    required int targetRoomId,
    required List<int> messageIds,
  }) async {
    final ids = messageIds.toSet().toList(growable: false);
    if (sourceRoomId <= 0 ||
        targetRoomId <= 0 ||
        sourceRoomId == targetRoomId ||
        ids.isEmpty ||
        ids.length > 50 ||
        ids.any((id) => id <= 0)) {
      throw const ZenoraApiException('INVALID_SELECTION_LIMIT', 422);
    }
    final csrf = await getCsrfToken();
    final response = await dio.post(
      'messages_bulk_forward.php',
      data: FormData.fromMap(<String, dynamic>{
        'source_room_id': sourceRoomId,
        'target_room_id': targetRoomId,
        'message_ids': jsonEncode(ids),
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    final rawIds = payload['ids'];
    final createdIds = rawIds is List
        ? rawIds
            .map((value) => int.tryParse(value.toString()) ?? 0)
            .where((id) => id > 0)
            .toList(growable: false)
        : const <int>[];
    final forwardedCount =
        int.tryParse((payload['forwarded_count'] ?? '').toString()) ?? 0;
    if (payload['ok'] != true ||
        forwardedCount != ids.length ||
        createdIds.length != ids.length) {
      throw ZenoraApiException(
        (payload['error'] ?? 'BULK_FORWARD_RESPONSE_INVALID').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Deletes one or more existing Zenora messages using the authenticated PHP session.
  /// The server is authoritative for membership, ownership and delete permissions.
  Future<Map<String, dynamic>> deleteMessages({
    required int roomId,
    required List<int> messageIds,
    required String deleteScope,
  }) async {
    final ids = messageIds.toSet().toList(growable: false);
    if (roomId <= 0 || ids.isEmpty || ids.length > 50 ||
        ids.any((id) => id <= 0) ||
        !const <String>{'me', 'both'}.contains(deleteScope)) {
      throw const ZenoraApiException('INVALID_MESSAGE_DELETE_REQUEST', 422);
    }
    final csrf = await getCsrfToken();
    final isBulk = ids.length > 1;
    final response = await dio.post(
      isBulk ? 'messages_bulk_delete.php' : 'message_delete.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        if (isBulk) 'message_ids': jsonEncode(ids) else 'id': ids.single,
        'delete_scope': deleteScope,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    final rawDeletedIds = payload['deleted_message_ids'];
    final deletedIds = rawDeletedIds is List
        ? rawDeletedIds.map((value) => int.tryParse(value.toString()) ?? 0)
            .where((id) => id > 0).toSet()
        : <int>{};
    if (payload['ok'] != true || deletedIds.length != ids.length ||
        !deletedIds.containsAll(ids) || payload['delete_scope'] != deleteScope) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_DELETE_NOT_CONFIRMED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Sends text using the same PHP cookie session and CSRF contract as login.
  Future<Map<String, dynamic>> sendTextMessage({
    required int roomId,
    required String text,
    required String clientMessageId,
    int replyToId = 0,
    int channelThreadChannelRoomId = 0,
    int channelThreadChannelMessageId = 0,
  }) async {
    if ((channelThreadChannelRoomId > 0) != (channelThreadChannelMessageId > 0)) {
      throw const ZenoraApiException('Incomplete channel discussion context.', 422);
    }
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
        if (channelThreadChannelRoomId > 0) 'channel_thread_channel_room_id': channelThreadChannelRoomId,
        if (channelThreadChannelMessageId > 0) 'channel_thread_channel_message_id': channelThreadChannelMessageId,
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


  /// Loads the same account-scoped sticker catalogue used by Zenora Web.
  Future<Map<String, dynamic>> fetchStickerCatalog() async {
    final response = await dio.get(
      'stickers_list.php',
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true ||
        payload['packs'] is! List ||
        payload['preferences'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'STICKER_CATALOG_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Persists sticker favourites and installed packs using Zenora Web's API.
  Future<Map<String, dynamic>> saveStickerPreferences({
    required List<String> favorites,
    required List<String> enabledPacks,
  }) async {
    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) csrf = await getCsrfToken();
    final response = await dio.post(
      'sticker_preferences.php',
      data: FormData.fromMap(<String, dynamic>{
        'favorites': jsonEncode(favorites),
        'enabled_packs': jsonEncode(enabledPacks),
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['preferences'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'STICKER_PREFERENCES_SAVE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }


  /// Sends a catalogue sticker by its pack/file token. No media upload is needed:
  /// message_send.php validates the token and links the shared pack asset.
  Future<Map<String, dynamic>> sendStickerMessage({
    required int roomId,
    required String stickerName,
    int replyToId = 0,
  }) async {
    final token = stickerName.trim().replaceAll('\\', '/');
    final extension = token.toLowerCase();
    final allowedMatch = RegExp(r'^[A-Za-z0-9._/-]+').matchAsPrefix(token);
    final validToken = token.isNotEmpty &&
        !token.startsWith('/') &&
        !token.contains('..') &&
        token.split('/').length >= 2 &&
        token.split('/').every((part) => part.isNotEmpty && part != '.' && part != '..') &&
        allowedMatch?.group(0) == token &&
        (extension.endsWith('.webp') || extension.endsWith('.webm'));
    if (roomId <= 0 || replyToId < 0 || !validToken) {
      throw const ZenoraApiException('INVALID_STICKER', 422);
    }

    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) csrf = await getCsrfToken();
    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': '',
        'sticker': token,
        'reply_to_id': replyToId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'STICKER_SEND_FAILED').toString(),
        response.statusCode ?? 502,
      );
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
    int? visibleFromId,
    int? visibleToId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    if ((visibleFromId == null) != (visibleToId == null) ||
        (visibleFromId != null &&
            (visibleFromId <= 0 ||
                visibleToId! < visibleFromId ||
                visibleToId != lastReadId))) {
      throw const ZenoraApiException('Invalid visible read range.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'last_read_id': lastReadId,
        if (visibleFromId != null) 'visible_from_id': visibleFromId,
        if (visibleToId != null) 'visible_to_id': visibleToId,
      }),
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

  Future<Map<String, dynamic>> fetchMentionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MENTION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchReactionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'reaction_mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'REACTION_NOTIFICATION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<void> markMentionNotificationRead({
    required int roomId,
    required int mentionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'mentions_read.php',
      roomId: roomId,
      notificationField: 'mention_id',
      notificationId: mentionId,
    );
  }

  Future<void> markReactionNotificationRead({
    required int roomId,
    required int reactionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'reaction_mentions_read.php',
      roomId: roomId,
      notificationField: 'reaction_id',
      notificationId: reactionId,
    );
  }

  Future<void> _markSingleGroupNotificationRead({
    required String endpoint,
    required int roomId,
    required String notificationField,
    required int notificationId,
  }) async {
    if (roomId <= 0 || notificationId <= 0) {
      throw const ZenoraApiException('Invalid notification identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await _postGroupNotificationRead(
      endpoint: endpoint,
      roomId: roomId,
      notificationId: notificationId,
      notificationField: notificationField,
      csrf: csrf,
    );
  }

  /// The range-based method is retained for compatibility with any explicit
  /// bulk-read caller. Chat viewport sync must not call it: notification
  /// cursors advance only after an explicit notification jump.
  Future<void> markGroupChatNotificationsRead({
    required int roomId,
    required int maxMessageId,
  }) async {
    if (roomId <= 0 || maxMessageId <= 0) {
      throw const ZenoraApiException('Invalid group notification cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await Future.wait<void>(<Future<void>>[
      _postGroupNotificationRead(
        endpoint: 'mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
      _postGroupNotificationRead(
        endpoint: 'reaction_mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
    ]);
  }
  Future<void> _postGroupNotificationRead({
    required String endpoint,
    required int roomId,
    int? maxMessageId,
    int? notificationId,
    String? notificationField,
    required String csrf,
  }) async {
    final fields = <String, dynamic>{'room_id': roomId};
    if (maxMessageId != null && maxMessageId > 0) {
      fields['max_message_id'] = maxMessageId;
    } else if (notificationId != null &&
        notificationId > 0 &&
        notificationField != null &&
        notificationField.isNotEmpty) {
      fields[notificationField] = notificationId;
    } else {
      throw const ZenoraApiException('Invalid notification read cursor.', 422);
    }
    final response = await dio.post(
      endpoint,
      data: FormData.fromMap(fields),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_NOTIFICATION_READ_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  /// Resolves an invitation token with the same authenticated PHP session used by Web.
  /// The server deliberately returns only the room details needed by an invite landing.
  Future<Map<String, dynamic>> resolveRoomInvite({
    required String token,
  }) async {
    final normalized = token.trim();
    if (!RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(normalized)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'room_invite_resolve.php',
        queryParameters: <String, dynamic>{'token': normalized},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final room = _asStringMap(payload['room']);
      if (payload['ok'] != true ||
          room.isEmpty ||
          _positiveInt(room['id']) <= 0 ||
          !const <String>{'group', 'channel'}.contains(
            (room['type'] ?? '').toString().toLowerCase(),
          )) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      return room;
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Finds one public group/channel by its public username. Exact matching is
  /// required; a partial search result must never open a different room.
  Future<Map<String, dynamic>> searchPublicRoomByUsername({
    required String username,
  }) async {
    final normalized = username.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_]{3,31}$').hasMatch(normalized) ||
        normalized.endsWith('_')) {
      throw const ZenoraApiException('ROOM_USERNAME_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'search.php',
        queryParameters: <String, dynamic>{
          'q': normalized,
          'scope': 'rooms',
          'limit': 30,
        },
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final results = _asStringMap(payload['results']);
      final rawRooms = results['rooms'];
      if (payload['ok'] != true || rawRooms is! List) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      for (final raw in rawRooms) {
        final room = _asStringMap(raw);
        final returnedUsername = (room['room_chat_id'] ?? '')
            .toString().trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
        if (returnedUsername == normalized &&
            _positiveInt(room['id']) > 0 &&
            const <String>{'group', 'channel'}.contains(
              (room['type'] ?? '').toString().toLowerCase(),
            )) {
          return room;
        }
      }
      throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Joins a public room or uses a private invite token. The API remains the
  /// authority for bans, token limits, approval requests and duplicate joins.
  Future<Map<String, dynamic>> joinRoom({
    required int roomId,
    String inviteToken = '',
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    final token = inviteToken.trim();
    if (token.isNotEmpty &&
        !RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(token)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_join.php',
      <String, dynamic>{
        'room_id': roomId,
        if (token.isNotEmpty) 'invite_token': token,
      },
    );
  }

  static int _positiveInt(dynamic value) {
    final parsed = int.tryParse((value ?? '').toString()) ?? 0;
    return parsed > 0 ? parsed : 0;
  }

  /// Loads the server-authoritative management profile for a group or channel.
  /// The response is deliberately fetched on demand so stale room-list snapshots
  /// never grant or deny management access.
  Future<Map<String, dynamic>> fetchRoomProfile({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    Response<dynamic> response;
    try {
      response = await dio.get(
        'room_profile_get.php',
        queryParameters: <String, dynamic>{'room_id': roomId},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
    final payload = _asStringMap(response.data);
    final room = payload['room'];
    if (payload['ok'] != true || room is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    final profile = _asStringMap(room);
    final returnedRoomId = int.tryParse((profile['id'] ?? '').toString()) ?? 0;
    final returnedType = (profile['type'] ?? '').toString().toLowerCase();
    if (returnedRoomId != roomId ||
        !const <String>{'group', 'channel'}.contains(returnedType)) {
      throw const ZenoraApiException('ROOM_PROFILE_RESPONSE_MISMATCH', 502);
    }
    return profile;
  }

  /// Persists the existing profile fields through the same endpoint used by
  /// ZenoraChat Web. A caller must supply the currently stored public chat ID
  /// when the room is public; bio and chat ID can be preserved without adding
  /// new native controls to the existing Telware screen.
  Future<Map<String, dynamic>> updateRoomProfile({
    required int roomId,
    required String name,
    required String chatId,
    required String bio,
    File? avatar,
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    if (roomId <= 0 || name.trim().isEmpty) {
      throw const ZenoraApiException('ROOM_ID_AND_NAME_REQUIRED', 422);
    }
    final fields = <String, dynamic>{
      'room_id': roomId,
      'name': name.trim(),
      'chat_id': chatId.trim().replaceFirst(RegExp(r'^@'), ''),
      'bio': bio.trim(),
    };
    if (avatar != null) {
      if (!await avatar.exists()) {
        throw const ZenoraApiException('AVATAR_FILE_NOT_FOUND', 404);
      }
      final filename = avatar.uri.pathSegments.isNotEmpty
          ? avatar.uri.pathSegments.last
          : 'room-avatar.jpg';
      fields['avatar'] = await MultipartFile.fromFile(
        avatar.path,
        filename: filename,
      );
    }
    return postRoomManagementForm(
      'room_profile_update.php',
      fields,
      onSendProgress: onSendProgress,
    );
  }

  /// Updates public/private visibility using Zenora's owner-authorized API.
  /// The response is checked before the UI is allowed to present the change as
  /// saved; the Web endpoint remains the final authority for uniqueness.
  Future<Map<String, dynamic>> updateRoomVisibility({
    required int roomId,
    required String visibility,
    required String chatId,
  }) async {
    final normalized = visibility.trim().toLowerCase();
    if (roomId <= 0 || !const {'public', 'private'}.contains(normalized)) {
      throw const ZenoraApiException('ROOM_VISIBILITY_INVALID', 422);
    }
    final expectedChatId = normalized == 'public'
        ? chatId.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase()
        : '';
    if (normalized == 'public' && expectedChatId.isEmpty) {
      throw const ZenoraApiException('PUBLIC_USERNAME_REQUIRED', 422);
    }

    final response = await postRoomManagementForm(
      'room_visibility_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'visibility': normalized,
        'chat_id': expectedChatId,
      },
    );
    final responseRoomId =
        int.tryParse((response['room_id'] ?? '').toString()) ?? 0;
    final savedVisibility =
        (response['visibility'] ?? '').toString().trim().toLowerCase();
    final savedChatId =
        (response['chat_id'] ?? '').toString().trim().toLowerCase();
    final usernameEnabled = response['username_enabled'] == true ||
        response['username_enabled'].toString().trim() == '1';
    if (responseRoomId != roomId ||
        savedVisibility != normalized ||
        savedChatId != expectedChatId ||
        usernameEnabled != (normalized == 'public')) {
      throw const ZenoraApiException('SERVER_STATE_MISMATCH', 502);
    }
    return response;
  }

  /// Updates the existing group message policy through the web API.
  Future<Map<String, dynamic>> updateRoomChatPermissions({
    required int roomId,
    required Map<String, int> permissions,
  }) async {
    if (roomId <= 0 || permissions.isEmpty) {
      throw const ZenoraApiException('ROOM_PERMISSION_UPDATE_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{'room_id': roomId, ...permissions},
    );
  }

  /// Persists reaction availability and the room emoji allowlist for
  /// both groups and channels. The PHP endpoint validates room ownership,
  /// emoji validity, uniqueness and the 64-item server limit.
  Future<Map<String, dynamic>> updateRoomReactionSettings({
    required int roomId,
    required bool enabled,
    required List<String> allowedEmojis,
  }) async {
    final normalized = <String>[];
    for (final rawEmoji in allowedEmojis) {
      final emoji = rawEmoji.trim();
      if (emoji.isEmpty || normalized.contains(emoji)) continue;
      normalized.add(emoji);
    }
    if (roomId <= 0 || normalized.length > 64) {
      throw const ZenoraApiException('ROOM_REACTION_SETTINGS_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'allow_reactions': enabled ? 1 : 0,
        // The server interprets an empty array as "all emojis".
        'reaction_emoji_allowlist': jsonEncode(normalized),
      },
    );
  }

  /// Shared cookie-session + CSRF form transport for room-management APIs.
  /// Profile, visibility, permissions and invite-link mutations all use this
  /// one transport. A 419 refreshes the token and retries exactly once.
  Future<Map<String, dynamic>> postRoomManagementForm(
    String endpoint,
    Map<String, dynamic> fields, {
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    Future<Response<dynamic>> send(String csrf) {
      return dio.post(
        endpoint,
        data: FormData.fromMap(<String, dynamic>{...fields, 'csrf': csrf}),
        options: Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        ),
        onSendProgress: onSendProgress,
      );
    }

    var csrf = await getCsrfToken();
    late Response<dynamic> response;
    try {
      response = await send(csrf);
    } on DioException catch (error) {
      if (error.response?.statusCode != 419) {
        final payload = _asStringMap(error.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          error.response?.statusCode ?? 502,
        );
      }
      csrf = await getCsrfToken(forceRefresh: true);
      try {
        response = await send(csrf);
      } on DioException catch (retryError) {
        final payload = _asStringMap(retryError.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          retryError.response?.statusCode ?? 502,
        );
      }
    }

    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Runs one server-authoritative multi-chat operation through the same
  /// endpoint used by ZenoraChat Web. Requests use the existing cookie session
  /// and CSRF form transport; no parallel Telware API is involved.
  Future<Map<String, dynamic>> bulkChatAction({
    required String action,
    required List<int> roomIds,
    required String operationId,
    Map<String, String> deleteScopes = const <String, String>{},
  }) async {
    const allowedActions = <String>{'delete', 'pin', 'unpin', 'mute', 'unmute', 'archive', 'unarchive', 'unarchive_restore', 'move_pin_top'};
    final ids = roomIds.toSet().toList(growable: false);
    if (!allowedActions.contains(action) ||
        ids.isEmpty ||
        ids.length > 500 ||
        ids.any((id) => id <= 0) ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException('INVALID_BULK_CHAT_ACTION', 422);
    }

    final fields = <String, dynamic>{
      'action': action,
      'room_ids': jsonEncode(ids),
      'operation_id': operationId.trim(),
    };

    if (action == 'delete') {
      final idSet = ids.map((id) => id.toString()).toSet();
      if (deleteScopes.keys.any((id) => !idSet.contains(id))) {
        throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
      }
      final normalizedScopes = <String, String>{};
      for (final id in ids) {
        final scope = deleteScopes[id.toString()] ?? 'me';
        if (!const <String>{'me', 'both'}.contains(scope)) {
          throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
        }
        normalizedScopes[id.toString()] = scope;
      }
      fields['delete_scopes'] = jsonEncode(normalizedScopes);
    } else if (deleteScopes.isNotEmpty) {
      throw const ZenoraApiException('DELETE_SCOPE_NOT_ALLOWED', 422);
    }

    if (action == 'mute') {
      // Match the current Web client: mute indefinitely unless a duration
      // picker is introduced as a separate, explicitly requested feature.
      fields['mute_seconds'] = 0;
    }

    return postRoomManagementForm('chat_bulk_action.php', fields);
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



  Future<Map<String, dynamic>> fetchParticipants({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    final response = await dio.get(
      'participants.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PARTICIPANTS_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupReadStates({
    required int roomId,
    required int fromMessageId,
    required int toMessageId,
  }) async {
    if (roomId <= 0 || fromMessageId <= 0 || toMessageId < fromMessageId) {
      throw const ZenoraApiException('Invalid group read-state window.', 422);
    }
    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': 1,
        'include_group_read_state': 1,
        'read_state_from_id': fromMessageId,
        'read_state_to_id': toMessageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['group_read_states'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_READ_STATE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupMessageReaders({
    required int roomId,
    required int messageId,
  }) async {
    if (roomId <= 0 || messageId <= 0) {
      throw const ZenoraApiException('Invalid group message identifier.', 422);
    }
    final response = await dio.get(
      'group_message_readers.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'message_id': messageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_MESSAGE_READERS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Fetches the canonical pin list for a room from Zenora. This is the
  /// source of truth for both the active pin banner and the existing pin list.
  Future<Map<String, dynamic>> fetchPinnedMessages({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'pinned_messages_list.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['pinned_messages'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PINNED_MESSAGES_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Resolves the current user's scope options and existing pins for a message.
  Future<Map<String, dynamic>> fetchMessagePinContext({
    required int messageId,
  }) async {
    if (messageId <= 0) {
      throw const ZenoraApiException('Invalid message identifier.', 422);
    }
    final response = await dio.get(
      'message_pin_context.php',
      queryParameters: <String, dynamic>{'message_id': messageId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PIN_CONTEXT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> pinMessage({
    required int messageId,
    required String scope,
    bool notifyMembers = true,
  }) async {
    if (messageId <= 0 || !const <String>{'both', 'me', 'shared'}.contains(scope)) {
      throw const ZenoraApiException('Invalid pin target or scope.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_pin.php',
      data: FormData.fromMap(<String, dynamic>{
        'message_id': messageId,
        'scope': scope,
        'notify_members': notifyMembers ? 1 : 0,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_PIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> unpinMessage({
    required int pinId,
    required int roomId,
  }) async {
    if (pinId <= 0 || roomId <= 0) {
      throw const ZenoraApiException('Invalid pin identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_unpin.php',
      data: FormData.fromMap(<String, dynamic>{
        'pin_id': pinId,
        'room_id': roomId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_UNPIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Toggles the current user's reaction using Zenora Web's CSRF/session contract.
  /// The server decides whether the tap adds, changes or removes the reaction.
  Future<Map<String, dynamic>> toggleMessageReaction({
    required int messageId,
    required String emoji,
  }) async {
    final normalizedEmoji = emoji.trim();
    if (messageId <= 0 || normalizedEmoji.isEmpty) {
      throw const ZenoraApiException('INVALID_REACTION_REQUEST', 422);
    }
    final payload = await postRoomManagementForm(
      'message_react.php',
      <String, dynamic>{
        'message_id': messageId,
        'emoji': normalizedEmoji,
      },
    );
    final responseMessageId =
        int.tryParse((payload['message_id'] ?? '').toString()) ?? 0;
    if (responseMessageId != messageId || payload['reactions'] is! List) {
      throw const ZenoraApiException('REACTION_RESPONSE_MISMATCH', 502);
    }
    return payload;
  }

  /// Loads the existing Zenora reaction-details contract. Channel and
  /// channel-mirror privacy rules remain authoritative on the server.
  Future<Map<String, dynamic>> fetchMessageReactionDetails({
    required int messageId,
    String emoji = '',
    int limit = 30,
    String? cursor,
  }) async {
    if (messageId <= 0 || limit < 1 || limit > 50) {
      throw const ZenoraApiException('INVALID_REACTION_DETAILS_QUERY', 422);
    }
    final normalizedEmoji = emoji.trim();
    final normalizedCursor = (cursor ?? '').trim();
    final response = await dio.get(
      'message_reaction_details.php',
      queryParameters: <String, dynamic>{
        'message_id': messageId,
        'limit': limit,
        if (normalizedEmoji.isNotEmpty) 'emoji': normalizedEmoji,
        if (normalizedCursor.isNotEmpty) 'cursor': normalizedCursor,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true ||
        int.tryParse((payload['message_id'] ?? '').toString()) != messageId ||
        payload['groups'] is! List ||
        payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_REACTION_DETAILS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Reads room-scoped message mutation events. Personal DM pins are filtered
  /// by the server and only returned to the account that created them.
  Future<Map<String, dynamic>> fetchMessageMutationEvents({
    required int roomId,
    int afterEventId = 0,
    int limit = 50,
  }) async {
    if (roomId <= 0 || afterEventId < 0 || limit < 1 || limit > 100) {
      throw const ZenoraApiException('Invalid mutation event cursor.', 422);
    }
    final response = await dio.get(
      'message_mutation_events.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'after_event_id': afterEventId,
        'limit': limit,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['events'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_MUTATION_EVENTS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }


  /// Persistent event and status cursors let the native client resume sync
  /// after process death without replaying the complete conversation history.
  Future<int> loadMutationEventCursor(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('mutation-event-cursor:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMutationEventCursor(String roomId, int cursor) async {
    if (roomId.trim().isEmpty || cursor < 0) return;
    await _sessionBox.put('mutation-event-cursor:$roomId', cursor.toString());
  }

  Future<int> loadMessageSyncWatermark(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('message-sync-watermark:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMessageSyncWatermark(String roomId, int unixSeconds) async {
    if (roomId.trim().isEmpty || unixSeconds <= 0) return;
    await _sessionBox.put('message-sync-watermark:$roomId', unixSeconds.toString());
  }

  /// Typing uses Zenora's existing PHP endpoints, cookie session and CSRF.
  Future<Map<String, dynamic>> updateTypingState({
    required int roomId,
    required bool isTyping,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'typing_update.php',
      data: FormData.fromMap({
        'room_id': roomId,
        'is_typing': isTyping ? 1 : 0,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchTypingStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'typing_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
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
    _avatarBytesCache.clear();
    _reactionAvatarBytesCache.clear();
    _pendingCookieWrite = false;
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
      _clearSessionPending = false;
      _cookiesLoaded = true;
    } else {
      _clearSessionPending = true;
      _cookiesLoaded = false;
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
    if (owner._isTrustedZenoraUri(options.uri)) {
      await owner._ensureCookiesLoaded();
      final cookie = owner._cookieHeader();
      if (cookie.isNotEmpty) {
        options.headers['Cookie'] = cookie;
      }
    } else {
      options.headers.remove('Cookie');
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(
      response.headers.map['set-cookie'] ?? const [],
      sourceUri: response.requestOptions.uri,
    );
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
        sourceUri: response.requestOptions.uri,
      );
    }
    handler.next(err);
  }
}
, caseSensitive: false)
            .hasMatch(token)) {
      throw const ZenoraApiException('INVALID_STICKER', 422);
    }

    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) csrf = await getCsrfToken();
    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': '',
        'sticker': token,
        'reply_to_id': replyToId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'STICKER_SEND_FAILED').toString(),
        response.statusCode ?? 502,
      );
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
    int? visibleFromId,
    int? visibleToId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    if ((visibleFromId == null) != (visibleToId == null) ||
        (visibleFromId != null &&
            (visibleFromId <= 0 ||
                visibleToId! < visibleFromId ||
                visibleToId != lastReadId))) {
      throw const ZenoraApiException('Invalid visible read range.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'last_read_id': lastReadId,
        if (visibleFromId != null) 'visible_from_id': visibleFromId,
        if (visibleToId != null) 'visible_to_id': visibleToId,
      }),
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

  Future<Map<String, dynamic>> fetchMentionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MENTION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchReactionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'reaction_mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'REACTION_NOTIFICATION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<void> markMentionNotificationRead({
    required int roomId,
    required int mentionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'mentions_read.php',
      roomId: roomId,
      notificationField: 'mention_id',
      notificationId: mentionId,
    );
  }

  Future<void> markReactionNotificationRead({
    required int roomId,
    required int reactionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'reaction_mentions_read.php',
      roomId: roomId,
      notificationField: 'reaction_id',
      notificationId: reactionId,
    );
  }

  Future<void> _markSingleGroupNotificationRead({
    required String endpoint,
    required int roomId,
    required String notificationField,
    required int notificationId,
  }) async {
    if (roomId <= 0 || notificationId <= 0) {
      throw const ZenoraApiException('Invalid notification identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await _postGroupNotificationRead(
      endpoint: endpoint,
      roomId: roomId,
      notificationId: notificationId,
      notificationField: notificationField,
      csrf: csrf,
    );
  }

  /// The range-based method is retained for compatibility with any explicit
  /// bulk-read caller. Chat viewport sync must not call it: notification
  /// cursors advance only after an explicit notification jump.
  Future<void> markGroupChatNotificationsRead({
    required int roomId,
    required int maxMessageId,
  }) async {
    if (roomId <= 0 || maxMessageId <= 0) {
      throw const ZenoraApiException('Invalid group notification cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await Future.wait<void>(<Future<void>>[
      _postGroupNotificationRead(
        endpoint: 'mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
      _postGroupNotificationRead(
        endpoint: 'reaction_mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
    ]);
  }
  Future<void> _postGroupNotificationRead({
    required String endpoint,
    required int roomId,
    int? maxMessageId,
    int? notificationId,
    String? notificationField,
    required String csrf,
  }) async {
    final fields = <String, dynamic>{'room_id': roomId};
    if (maxMessageId != null && maxMessageId > 0) {
      fields['max_message_id'] = maxMessageId;
    } else if (notificationId != null &&
        notificationId > 0 &&
        notificationField != null &&
        notificationField.isNotEmpty) {
      fields[notificationField] = notificationId;
    } else {
      throw const ZenoraApiException('Invalid notification read cursor.', 422);
    }
    final response = await dio.post(
      endpoint,
      data: FormData.fromMap(fields),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_NOTIFICATION_READ_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  /// Resolves an invitation token with the same authenticated PHP session used by Web.
  /// The server deliberately returns only the room details needed by an invite landing.
  Future<Map<String, dynamic>> resolveRoomInvite({
    required String token,
  }) async {
    final normalized = token.trim();
    if (!RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(normalized)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'room_invite_resolve.php',
        queryParameters: <String, dynamic>{'token': normalized},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final room = _asStringMap(payload['room']);
      if (payload['ok'] != true ||
          room.isEmpty ||
          _positiveInt(room['id']) <= 0 ||
          !const <String>{'group', 'channel'}.contains(
            (room['type'] ?? '').toString().toLowerCase(),
          )) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      return room;
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Finds one public group/channel by its public username. Exact matching is
  /// required; a partial search result must never open a different room.
  Future<Map<String, dynamic>> searchPublicRoomByUsername({
    required String username,
  }) async {
    final normalized = username.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_]{3,31}$').hasMatch(normalized) ||
        normalized.endsWith('_')) {
      throw const ZenoraApiException('ROOM_USERNAME_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'search.php',
        queryParameters: <String, dynamic>{
          'q': normalized,
          'scope': 'rooms',
          'limit': 30,
        },
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final results = _asStringMap(payload['results']);
      final rawRooms = results['rooms'];
      if (payload['ok'] != true || rawRooms is! List) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      for (final raw in rawRooms) {
        final room = _asStringMap(raw);
        final returnedUsername = (room['room_chat_id'] ?? '')
            .toString().trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
        if (returnedUsername == normalized &&
            _positiveInt(room['id']) > 0 &&
            const <String>{'group', 'channel'}.contains(
              (room['type'] ?? '').toString().toLowerCase(),
            )) {
          return room;
        }
      }
      throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Joins a public room or uses a private invite token. The API remains the
  /// authority for bans, token limits, approval requests and duplicate joins.
  Future<Map<String, dynamic>> joinRoom({
    required int roomId,
    String inviteToken = '',
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    final token = inviteToken.trim();
    if (token.isNotEmpty &&
        !RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(token)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_join.php',
      <String, dynamic>{
        'room_id': roomId,
        if (token.isNotEmpty) 'invite_token': token,
      },
    );
  }

  static int _positiveInt(dynamic value) {
    final parsed = int.tryParse((value ?? '').toString()) ?? 0;
    return parsed > 0 ? parsed : 0;
  }

  /// Loads the server-authoritative management profile for a group or channel.
  /// The response is deliberately fetched on demand so stale room-list snapshots
  /// never grant or deny management access.
  Future<Map<String, dynamic>> fetchRoomProfile({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    Response<dynamic> response;
    try {
      response = await dio.get(
        'room_profile_get.php',
        queryParameters: <String, dynamic>{'room_id': roomId},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
    final payload = _asStringMap(response.data);
    final room = payload['room'];
    if (payload['ok'] != true || room is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    final profile = _asStringMap(room);
    final returnedRoomId = int.tryParse((profile['id'] ?? '').toString()) ?? 0;
    final returnedType = (profile['type'] ?? '').toString().toLowerCase();
    if (returnedRoomId != roomId ||
        !const <String>{'group', 'channel'}.contains(returnedType)) {
      throw const ZenoraApiException('ROOM_PROFILE_RESPONSE_MISMATCH', 502);
    }
    return profile;
  }

  /// Persists the existing profile fields through the same endpoint used by
  /// ZenoraChat Web. A caller must supply the currently stored public chat ID
  /// when the room is public; bio and chat ID can be preserved without adding
  /// new native controls to the existing Telware screen.
  Future<Map<String, dynamic>> updateRoomProfile({
    required int roomId,
    required String name,
    required String chatId,
    required String bio,
    File? avatar,
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    if (roomId <= 0 || name.trim().isEmpty) {
      throw const ZenoraApiException('ROOM_ID_AND_NAME_REQUIRED', 422);
    }
    final fields = <String, dynamic>{
      'room_id': roomId,
      'name': name.trim(),
      'chat_id': chatId.trim().replaceFirst(RegExp(r'^@'), ''),
      'bio': bio.trim(),
    };
    if (avatar != null) {
      if (!await avatar.exists()) {
        throw const ZenoraApiException('AVATAR_FILE_NOT_FOUND', 404);
      }
      final filename = avatar.uri.pathSegments.isNotEmpty
          ? avatar.uri.pathSegments.last
          : 'room-avatar.jpg';
      fields['avatar'] = await MultipartFile.fromFile(
        avatar.path,
        filename: filename,
      );
    }
    return postRoomManagementForm(
      'room_profile_update.php',
      fields,
      onSendProgress: onSendProgress,
    );
  }

  /// Updates public/private visibility using Zenora's owner-authorized API.
  /// The response is checked before the UI is allowed to present the change as
  /// saved; the Web endpoint remains the final authority for uniqueness.
  Future<Map<String, dynamic>> updateRoomVisibility({
    required int roomId,
    required String visibility,
    required String chatId,
  }) async {
    final normalized = visibility.trim().toLowerCase();
    if (roomId <= 0 || !const {'public', 'private'}.contains(normalized)) {
      throw const ZenoraApiException('ROOM_VISIBILITY_INVALID', 422);
    }
    final expectedChatId = normalized == 'public'
        ? chatId.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase()
        : '';
    if (normalized == 'public' && expectedChatId.isEmpty) {
      throw const ZenoraApiException('PUBLIC_USERNAME_REQUIRED', 422);
    }

    final response = await postRoomManagementForm(
      'room_visibility_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'visibility': normalized,
        'chat_id': expectedChatId,
      },
    );
    final responseRoomId =
        int.tryParse((response['room_id'] ?? '').toString()) ?? 0;
    final savedVisibility =
        (response['visibility'] ?? '').toString().trim().toLowerCase();
    final savedChatId =
        (response['chat_id'] ?? '').toString().trim().toLowerCase();
    final usernameEnabled = response['username_enabled'] == true ||
        response['username_enabled'].toString().trim() == '1';
    if (responseRoomId != roomId ||
        savedVisibility != normalized ||
        savedChatId != expectedChatId ||
        usernameEnabled != (normalized == 'public')) {
      throw const ZenoraApiException('SERVER_STATE_MISMATCH', 502);
    }
    return response;
  }

  /// Updates the existing group message policy through the web API.
  Future<Map<String, dynamic>> updateRoomChatPermissions({
    required int roomId,
    required Map<String, int> permissions,
  }) async {
    if (roomId <= 0 || permissions.isEmpty) {
      throw const ZenoraApiException('ROOM_PERMISSION_UPDATE_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{'room_id': roomId, ...permissions},
    );
  }

  /// Persists reaction availability and the room emoji allowlist for
  /// both groups and channels. The PHP endpoint validates room ownership,
  /// emoji validity, uniqueness and the 64-item server limit.
  Future<Map<String, dynamic>> updateRoomReactionSettings({
    required int roomId,
    required bool enabled,
    required List<String> allowedEmojis,
  }) async {
    final normalized = <String>[];
    for (final rawEmoji in allowedEmojis) {
      final emoji = rawEmoji.trim();
      if (emoji.isEmpty || normalized.contains(emoji)) continue;
      normalized.add(emoji);
    }
    if (roomId <= 0 || normalized.length > 64) {
      throw const ZenoraApiException('ROOM_REACTION_SETTINGS_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'allow_reactions': enabled ? 1 : 0,
        // The server interprets an empty array as "all emojis".
        'reaction_emoji_allowlist': jsonEncode(normalized),
      },
    );
  }

  /// Shared cookie-session + CSRF form transport for room-management APIs.
  /// Profile, visibility, permissions and invite-link mutations all use this
  /// one transport. A 419 refreshes the token and retries exactly once.
  Future<Map<String, dynamic>> postRoomManagementForm(
    String endpoint,
    Map<String, dynamic> fields, {
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    Future<Response<dynamic>> send(String csrf) {
      return dio.post(
        endpoint,
        data: FormData.fromMap(<String, dynamic>{...fields, 'csrf': csrf}),
        options: Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        ),
        onSendProgress: onSendProgress,
      );
    }

    var csrf = await getCsrfToken();
    late Response<dynamic> response;
    try {
      response = await send(csrf);
    } on DioException catch (error) {
      if (error.response?.statusCode != 419) {
        final payload = _asStringMap(error.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          error.response?.statusCode ?? 502,
        );
      }
      csrf = await getCsrfToken(forceRefresh: true);
      try {
        response = await send(csrf);
      } on DioException catch (retryError) {
        final payload = _asStringMap(retryError.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          retryError.response?.statusCode ?? 502,
        );
      }
    }

    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Runs one server-authoritative multi-chat operation through the same
  /// endpoint used by ZenoraChat Web. Requests use the existing cookie session
  /// and CSRF form transport; no parallel Telware API is involved.
  Future<Map<String, dynamic>> bulkChatAction({
    required String action,
    required List<int> roomIds,
    required String operationId,
    Map<String, String> deleteScopes = const <String, String>{},
  }) async {
    const allowedActions = <String>{'delete', 'pin', 'unpin', 'mute', 'unmute', 'archive', 'unarchive', 'unarchive_restore', 'move_pin_top'};
    final ids = roomIds.toSet().toList(growable: false);
    if (!allowedActions.contains(action) ||
        ids.isEmpty ||
        ids.length > 500 ||
        ids.any((id) => id <= 0) ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException('INVALID_BULK_CHAT_ACTION', 422);
    }

    final fields = <String, dynamic>{
      'action': action,
      'room_ids': jsonEncode(ids),
      'operation_id': operationId.trim(),
    };

    if (action == 'delete') {
      final idSet = ids.map((id) => id.toString()).toSet();
      if (deleteScopes.keys.any((id) => !idSet.contains(id))) {
        throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
      }
      final normalizedScopes = <String, String>{};
      for (final id in ids) {
        final scope = deleteScopes[id.toString()] ?? 'me';
        if (!const <String>{'me', 'both'}.contains(scope)) {
          throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
        }
        normalizedScopes[id.toString()] = scope;
      }
      fields['delete_scopes'] = jsonEncode(normalizedScopes);
    } else if (deleteScopes.isNotEmpty) {
      throw const ZenoraApiException('DELETE_SCOPE_NOT_ALLOWED', 422);
    }

    if (action == 'mute') {
      // Match the current Web client: mute indefinitely unless a duration
      // picker is introduced as a separate, explicitly requested feature.
      fields['mute_seconds'] = 0;
    }

    return postRoomManagementForm('chat_bulk_action.php', fields);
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



  Future<Map<String, dynamic>> fetchParticipants({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    final response = await dio.get(
      'participants.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PARTICIPANTS_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupReadStates({
    required int roomId,
    required int fromMessageId,
    required int toMessageId,
  }) async {
    if (roomId <= 0 || fromMessageId <= 0 || toMessageId < fromMessageId) {
      throw const ZenoraApiException('Invalid group read-state window.', 422);
    }
    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': 1,
        'include_group_read_state': 1,
        'read_state_from_id': fromMessageId,
        'read_state_to_id': toMessageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['group_read_states'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_READ_STATE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupMessageReaders({
    required int roomId,
    required int messageId,
  }) async {
    if (roomId <= 0 || messageId <= 0) {
      throw const ZenoraApiException('Invalid group message identifier.', 422);
    }
    final response = await dio.get(
      'group_message_readers.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'message_id': messageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_MESSAGE_READERS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Fetches the canonical pin list for a room from Zenora. This is the
  /// source of truth for both the active pin banner and the existing pin list.
  Future<Map<String, dynamic>> fetchPinnedMessages({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'pinned_messages_list.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['pinned_messages'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PINNED_MESSAGES_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Resolves the current user's scope options and existing pins for a message.
  Future<Map<String, dynamic>> fetchMessagePinContext({
    required int messageId,
  }) async {
    if (messageId <= 0) {
      throw const ZenoraApiException('Invalid message identifier.', 422);
    }
    final response = await dio.get(
      'message_pin_context.php',
      queryParameters: <String, dynamic>{'message_id': messageId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PIN_CONTEXT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> pinMessage({
    required int messageId,
    required String scope,
    bool notifyMembers = true,
  }) async {
    if (messageId <= 0 || !const <String>{'both', 'me', 'shared'}.contains(scope)) {
      throw const ZenoraApiException('Invalid pin target or scope.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_pin.php',
      data: FormData.fromMap(<String, dynamic>{
        'message_id': messageId,
        'scope': scope,
        'notify_members': notifyMembers ? 1 : 0,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_PIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> unpinMessage({
    required int pinId,
    required int roomId,
  }) async {
    if (pinId <= 0 || roomId <= 0) {
      throw const ZenoraApiException('Invalid pin identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_unpin.php',
      data: FormData.fromMap(<String, dynamic>{
        'pin_id': pinId,
        'room_id': roomId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_UNPIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Toggles the current user's reaction using Zenora Web's CSRF/session contract.
  /// The server decides whether the tap adds, changes or removes the reaction.
  Future<Map<String, dynamic>> toggleMessageReaction({
    required int messageId,
    required String emoji,
  }) async {
    final normalizedEmoji = emoji.trim();
    if (messageId <= 0 || normalizedEmoji.isEmpty) {
      throw const ZenoraApiException('INVALID_REACTION_REQUEST', 422);
    }
    final payload = await postRoomManagementForm(
      'message_react.php',
      <String, dynamic>{
        'message_id': messageId,
        'emoji': normalizedEmoji,
      },
    );
    final responseMessageId =
        int.tryParse((payload['message_id'] ?? '').toString()) ?? 0;
    if (responseMessageId != messageId || payload['reactions'] is! List) {
      throw const ZenoraApiException('REACTION_RESPONSE_MISMATCH', 502);
    }
    return payload;
  }

  /// Loads the existing Zenora reaction-details contract. Channel and
  /// channel-mirror privacy rules remain authoritative on the server.
  Future<Map<String, dynamic>> fetchMessageReactionDetails({
    required int messageId,
    String emoji = '',
    int limit = 30,
    String? cursor,
  }) async {
    if (messageId <= 0 || limit < 1 || limit > 50) {
      throw const ZenoraApiException('INVALID_REACTION_DETAILS_QUERY', 422);
    }
    final normalizedEmoji = emoji.trim();
    final normalizedCursor = (cursor ?? '').trim();
    final response = await dio.get(
      'message_reaction_details.php',
      queryParameters: <String, dynamic>{
        'message_id': messageId,
        'limit': limit,
        if (normalizedEmoji.isNotEmpty) 'emoji': normalizedEmoji,
        if (normalizedCursor.isNotEmpty) 'cursor': normalizedCursor,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true ||
        int.tryParse((payload['message_id'] ?? '').toString()) != messageId ||
        payload['groups'] is! List ||
        payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_REACTION_DETAILS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Reads room-scoped message mutation events. Personal DM pins are filtered
  /// by the server and only returned to the account that created them.
  Future<Map<String, dynamic>> fetchMessageMutationEvents({
    required int roomId,
    int afterEventId = 0,
    int limit = 50,
  }) async {
    if (roomId <= 0 || afterEventId < 0 || limit < 1 || limit > 100) {
      throw const ZenoraApiException('Invalid mutation event cursor.', 422);
    }
    final response = await dio.get(
      'message_mutation_events.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'after_event_id': afterEventId,
        'limit': limit,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['events'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_MUTATION_EVENTS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }


  /// Persistent event and status cursors let the native client resume sync
  /// after process death without replaying the complete conversation history.
  Future<int> loadMutationEventCursor(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('mutation-event-cursor:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMutationEventCursor(String roomId, int cursor) async {
    if (roomId.trim().isEmpty || cursor < 0) return;
    await _sessionBox.put('mutation-event-cursor:$roomId', cursor.toString());
  }

  Future<int> loadMessageSyncWatermark(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('message-sync-watermark:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMessageSyncWatermark(String roomId, int unixSeconds) async {
    if (roomId.trim().isEmpty || unixSeconds <= 0) return;
    await _sessionBox.put('message-sync-watermark:$roomId', unixSeconds.toString());
  }

  /// Typing uses Zenora's existing PHP endpoints, cookie session and CSRF.
  Future<Map<String, dynamic>> updateTypingState({
    required int roomId,
    required bool isTyping,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'typing_update.php',
      data: FormData.fromMap({
        'room_id': roomId,
        'is_typing': isTyping ? 1 : 0,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchTypingStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'typing_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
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
    _avatarBytesCache.clear();
    _reactionAvatarBytesCache.clear();
    _pendingCookieWrite = false;
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
      _clearSessionPending = false;
      _cookiesLoaded = true;
    } else {
      _clearSessionPending = true;
      _cookiesLoaded = false;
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
    if (owner._isTrustedZenoraUri(options.uri)) {
      await owner._ensureCookiesLoaded();
      final cookie = owner._cookieHeader();
      if (cookie.isNotEmpty) {
        options.headers['Cookie'] = cookie;
      }
    } else {
      options.headers.remove('Cookie');
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(
      response.headers.map['set-cookie'] ?? const [],
      sourceUri: response.requestOptions.uri,
    );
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
        sourceUri: response.requestOptions.uri,
      );
    }
    handler.next(err);
  }
}
, caseSensitive: false).hasMatch(token);
    if (roomId <= 0 || replyToId < 0 || !validToken) {
      throw const ZenoraApiException('INVALID_STICKER', 422);
    }

    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) csrf = await getCsrfToken();
    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': '',
        'sticker': token,
        'reply_to_id': replyToId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'STICKER_SEND_FAILED').toString(),
        response.statusCode ?? 502,
      );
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
    int? visibleFromId,
    int? visibleToId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    if ((visibleFromId == null) != (visibleToId == null) ||
        (visibleFromId != null &&
            (visibleFromId <= 0 ||
                visibleToId! < visibleFromId ||
                visibleToId != lastReadId))) {
      throw const ZenoraApiException('Invalid visible read range.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'last_read_id': lastReadId,
        if (visibleFromId != null) 'visible_from_id': visibleFromId,
        if (visibleToId != null) 'visible_to_id': visibleToId,
      }),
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

  Future<Map<String, dynamic>> fetchMentionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MENTION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchReactionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'reaction_mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'REACTION_NOTIFICATION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<void> markMentionNotificationRead({
    required int roomId,
    required int mentionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'mentions_read.php',
      roomId: roomId,
      notificationField: 'mention_id',
      notificationId: mentionId,
    );
  }

  Future<void> markReactionNotificationRead({
    required int roomId,
    required int reactionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'reaction_mentions_read.php',
      roomId: roomId,
      notificationField: 'reaction_id',
      notificationId: reactionId,
    );
  }

  Future<void> _markSingleGroupNotificationRead({
    required String endpoint,
    required int roomId,
    required String notificationField,
    required int notificationId,
  }) async {
    if (roomId <= 0 || notificationId <= 0) {
      throw const ZenoraApiException('Invalid notification identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await _postGroupNotificationRead(
      endpoint: endpoint,
      roomId: roomId,
      notificationId: notificationId,
      notificationField: notificationField,
      csrf: csrf,
    );
  }

  /// The range-based method is retained for compatibility with any explicit
  /// bulk-read caller. Chat viewport sync must not call it: notification
  /// cursors advance only after an explicit notification jump.
  Future<void> markGroupChatNotificationsRead({
    required int roomId,
    required int maxMessageId,
  }) async {
    if (roomId <= 0 || maxMessageId <= 0) {
      throw const ZenoraApiException('Invalid group notification cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await Future.wait<void>(<Future<void>>[
      _postGroupNotificationRead(
        endpoint: 'mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
      _postGroupNotificationRead(
        endpoint: 'reaction_mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
    ]);
  }
  Future<void> _postGroupNotificationRead({
    required String endpoint,
    required int roomId,
    int? maxMessageId,
    int? notificationId,
    String? notificationField,
    required String csrf,
  }) async {
    final fields = <String, dynamic>{'room_id': roomId};
    if (maxMessageId != null && maxMessageId > 0) {
      fields['max_message_id'] = maxMessageId;
    } else if (notificationId != null &&
        notificationId > 0 &&
        notificationField != null &&
        notificationField.isNotEmpty) {
      fields[notificationField] = notificationId;
    } else {
      throw const ZenoraApiException('Invalid notification read cursor.', 422);
    }
    final response = await dio.post(
      endpoint,
      data: FormData.fromMap(fields),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_NOTIFICATION_READ_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  /// Resolves an invitation token with the same authenticated PHP session used by Web.
  /// The server deliberately returns only the room details needed by an invite landing.
  Future<Map<String, dynamic>> resolveRoomInvite({
    required String token,
  }) async {
    final normalized = token.trim();
    if (!RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(normalized)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'room_invite_resolve.php',
        queryParameters: <String, dynamic>{'token': normalized},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final room = _asStringMap(payload['room']);
      if (payload['ok'] != true ||
          room.isEmpty ||
          _positiveInt(room['id']) <= 0 ||
          !const <String>{'group', 'channel'}.contains(
            (room['type'] ?? '').toString().toLowerCase(),
          )) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      return room;
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Finds one public group/channel by its public username. Exact matching is
  /// required; a partial search result must never open a different room.
  Future<Map<String, dynamic>> searchPublicRoomByUsername({
    required String username,
  }) async {
    final normalized = username.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_]{3,31}$').hasMatch(normalized) ||
        normalized.endsWith('_')) {
      throw const ZenoraApiException('ROOM_USERNAME_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'search.php',
        queryParameters: <String, dynamic>{
          'q': normalized,
          'scope': 'rooms',
          'limit': 30,
        },
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final results = _asStringMap(payload['results']);
      final rawRooms = results['rooms'];
      if (payload['ok'] != true || rawRooms is! List) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      for (final raw in rawRooms) {
        final room = _asStringMap(raw);
        final returnedUsername = (room['room_chat_id'] ?? '')
            .toString().trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
        if (returnedUsername == normalized &&
            _positiveInt(room['id']) > 0 &&
            const <String>{'group', 'channel'}.contains(
              (room['type'] ?? '').toString().toLowerCase(),
            )) {
          return room;
        }
      }
      throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Joins a public room or uses a private invite token. The API remains the
  /// authority for bans, token limits, approval requests and duplicate joins.
  Future<Map<String, dynamic>> joinRoom({
    required int roomId,
    String inviteToken = '',
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    final token = inviteToken.trim();
    if (token.isNotEmpty &&
        !RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(token)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_join.php',
      <String, dynamic>{
        'room_id': roomId,
        if (token.isNotEmpty) 'invite_token': token,
      },
    );
  }

  static int _positiveInt(dynamic value) {
    final parsed = int.tryParse((value ?? '').toString()) ?? 0;
    return parsed > 0 ? parsed : 0;
  }

  /// Loads the server-authoritative management profile for a group or channel.
  /// The response is deliberately fetched on demand so stale room-list snapshots
  /// never grant or deny management access.
  Future<Map<String, dynamic>> fetchRoomProfile({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    Response<dynamic> response;
    try {
      response = await dio.get(
        'room_profile_get.php',
        queryParameters: <String, dynamic>{'room_id': roomId},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
    final payload = _asStringMap(response.data);
    final room = payload['room'];
    if (payload['ok'] != true || room is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    final profile = _asStringMap(room);
    final returnedRoomId = int.tryParse((profile['id'] ?? '').toString()) ?? 0;
    final returnedType = (profile['type'] ?? '').toString().toLowerCase();
    if (returnedRoomId != roomId ||
        !const <String>{'group', 'channel'}.contains(returnedType)) {
      throw const ZenoraApiException('ROOM_PROFILE_RESPONSE_MISMATCH', 502);
    }
    return profile;
  }

  /// Persists the existing profile fields through the same endpoint used by
  /// ZenoraChat Web. A caller must supply the currently stored public chat ID
  /// when the room is public; bio and chat ID can be preserved without adding
  /// new native controls to the existing Telware screen.
  Future<Map<String, dynamic>> updateRoomProfile({
    required int roomId,
    required String name,
    required String chatId,
    required String bio,
    File? avatar,
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    if (roomId <= 0 || name.trim().isEmpty) {
      throw const ZenoraApiException('ROOM_ID_AND_NAME_REQUIRED', 422);
    }
    final fields = <String, dynamic>{
      'room_id': roomId,
      'name': name.trim(),
      'chat_id': chatId.trim().replaceFirst(RegExp(r'^@'), ''),
      'bio': bio.trim(),
    };
    if (avatar != null) {
      if (!await avatar.exists()) {
        throw const ZenoraApiException('AVATAR_FILE_NOT_FOUND', 404);
      }
      final filename = avatar.uri.pathSegments.isNotEmpty
          ? avatar.uri.pathSegments.last
          : 'room-avatar.jpg';
      fields['avatar'] = await MultipartFile.fromFile(
        avatar.path,
        filename: filename,
      );
    }
    return postRoomManagementForm(
      'room_profile_update.php',
      fields,
      onSendProgress: onSendProgress,
    );
  }

  /// Updates public/private visibility using Zenora's owner-authorized API.
  /// The response is checked before the UI is allowed to present the change as
  /// saved; the Web endpoint remains the final authority for uniqueness.
  Future<Map<String, dynamic>> updateRoomVisibility({
    required int roomId,
    required String visibility,
    required String chatId,
  }) async {
    final normalized = visibility.trim().toLowerCase();
    if (roomId <= 0 || !const {'public', 'private'}.contains(normalized)) {
      throw const ZenoraApiException('ROOM_VISIBILITY_INVALID', 422);
    }
    final expectedChatId = normalized == 'public'
        ? chatId.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase()
        : '';
    if (normalized == 'public' && expectedChatId.isEmpty) {
      throw const ZenoraApiException('PUBLIC_USERNAME_REQUIRED', 422);
    }

    final response = await postRoomManagementForm(
      'room_visibility_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'visibility': normalized,
        'chat_id': expectedChatId,
      },
    );
    final responseRoomId =
        int.tryParse((response['room_id'] ?? '').toString()) ?? 0;
    final savedVisibility =
        (response['visibility'] ?? '').toString().trim().toLowerCase();
    final savedChatId =
        (response['chat_id'] ?? '').toString().trim().toLowerCase();
    final usernameEnabled = response['username_enabled'] == true ||
        response['username_enabled'].toString().trim() == '1';
    if (responseRoomId != roomId ||
        savedVisibility != normalized ||
        savedChatId != expectedChatId ||
        usernameEnabled != (normalized == 'public')) {
      throw const ZenoraApiException('SERVER_STATE_MISMATCH', 502);
    }
    return response;
  }

  /// Updates the existing group message policy through the web API.
  Future<Map<String, dynamic>> updateRoomChatPermissions({
    required int roomId,
    required Map<String, int> permissions,
  }) async {
    if (roomId <= 0 || permissions.isEmpty) {
      throw const ZenoraApiException('ROOM_PERMISSION_UPDATE_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{'room_id': roomId, ...permissions},
    );
  }

  /// Persists reaction availability and the room emoji allowlist for
  /// both groups and channels. The PHP endpoint validates room ownership,
  /// emoji validity, uniqueness and the 64-item server limit.
  Future<Map<String, dynamic>> updateRoomReactionSettings({
    required int roomId,
    required bool enabled,
    required List<String> allowedEmojis,
  }) async {
    final normalized = <String>[];
    for (final rawEmoji in allowedEmojis) {
      final emoji = rawEmoji.trim();
      if (emoji.isEmpty || normalized.contains(emoji)) continue;
      normalized.add(emoji);
    }
    if (roomId <= 0 || normalized.length > 64) {
      throw const ZenoraApiException('ROOM_REACTION_SETTINGS_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'allow_reactions': enabled ? 1 : 0,
        // The server interprets an empty array as "all emojis".
        'reaction_emoji_allowlist': jsonEncode(normalized),
      },
    );
  }

  /// Shared cookie-session + CSRF form transport for room-management APIs.
  /// Profile, visibility, permissions and invite-link mutations all use this
  /// one transport. A 419 refreshes the token and retries exactly once.
  Future<Map<String, dynamic>> postRoomManagementForm(
    String endpoint,
    Map<String, dynamic> fields, {
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    Future<Response<dynamic>> send(String csrf) {
      return dio.post(
        endpoint,
        data: FormData.fromMap(<String, dynamic>{...fields, 'csrf': csrf}),
        options: Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        ),
        onSendProgress: onSendProgress,
      );
    }

    var csrf = await getCsrfToken();
    late Response<dynamic> response;
    try {
      response = await send(csrf);
    } on DioException catch (error) {
      if (error.response?.statusCode != 419) {
        final payload = _asStringMap(error.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          error.response?.statusCode ?? 502,
        );
      }
      csrf = await getCsrfToken(forceRefresh: true);
      try {
        response = await send(csrf);
      } on DioException catch (retryError) {
        final payload = _asStringMap(retryError.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          retryError.response?.statusCode ?? 502,
        );
      }
    }

    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Runs one server-authoritative multi-chat operation through the same
  /// endpoint used by ZenoraChat Web. Requests use the existing cookie session
  /// and CSRF form transport; no parallel Telware API is involved.
  Future<Map<String, dynamic>> bulkChatAction({
    required String action,
    required List<int> roomIds,
    required String operationId,
    Map<String, String> deleteScopes = const <String, String>{},
  }) async {
    const allowedActions = <String>{'delete', 'pin', 'unpin', 'mute', 'unmute', 'archive', 'unarchive', 'unarchive_restore', 'move_pin_top'};
    final ids = roomIds.toSet().toList(growable: false);
    if (!allowedActions.contains(action) ||
        ids.isEmpty ||
        ids.length > 500 ||
        ids.any((id) => id <= 0) ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException('INVALID_BULK_CHAT_ACTION', 422);
    }

    final fields = <String, dynamic>{
      'action': action,
      'room_ids': jsonEncode(ids),
      'operation_id': operationId.trim(),
    };

    if (action == 'delete') {
      final idSet = ids.map((id) => id.toString()).toSet();
      if (deleteScopes.keys.any((id) => !idSet.contains(id))) {
        throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
      }
      final normalizedScopes = <String, String>{};
      for (final id in ids) {
        final scope = deleteScopes[id.toString()] ?? 'me';
        if (!const <String>{'me', 'both'}.contains(scope)) {
          throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
        }
        normalizedScopes[id.toString()] = scope;
      }
      fields['delete_scopes'] = jsonEncode(normalizedScopes);
    } else if (deleteScopes.isNotEmpty) {
      throw const ZenoraApiException('DELETE_SCOPE_NOT_ALLOWED', 422);
    }

    if (action == 'mute') {
      // Match the current Web client: mute indefinitely unless a duration
      // picker is introduced as a separate, explicitly requested feature.
      fields['mute_seconds'] = 0;
    }

    return postRoomManagementForm('chat_bulk_action.php', fields);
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



  Future<Map<String, dynamic>> fetchParticipants({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    final response = await dio.get(
      'participants.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PARTICIPANTS_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupReadStates({
    required int roomId,
    required int fromMessageId,
    required int toMessageId,
  }) async {
    if (roomId <= 0 || fromMessageId <= 0 || toMessageId < fromMessageId) {
      throw const ZenoraApiException('Invalid group read-state window.', 422);
    }
    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': 1,
        'include_group_read_state': 1,
        'read_state_from_id': fromMessageId,
        'read_state_to_id': toMessageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['group_read_states'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_READ_STATE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupMessageReaders({
    required int roomId,
    required int messageId,
  }) async {
    if (roomId <= 0 || messageId <= 0) {
      throw const ZenoraApiException('Invalid group message identifier.', 422);
    }
    final response = await dio.get(
      'group_message_readers.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'message_id': messageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_MESSAGE_READERS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Fetches the canonical pin list for a room from Zenora. This is the
  /// source of truth for both the active pin banner and the existing pin list.
  Future<Map<String, dynamic>> fetchPinnedMessages({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'pinned_messages_list.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['pinned_messages'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PINNED_MESSAGES_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Resolves the current user's scope options and existing pins for a message.
  Future<Map<String, dynamic>> fetchMessagePinContext({
    required int messageId,
  }) async {
    if (messageId <= 0) {
      throw const ZenoraApiException('Invalid message identifier.', 422);
    }
    final response = await dio.get(
      'message_pin_context.php',
      queryParameters: <String, dynamic>{'message_id': messageId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PIN_CONTEXT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> pinMessage({
    required int messageId,
    required String scope,
    bool notifyMembers = true,
  }) async {
    if (messageId <= 0 || !const <String>{'both', 'me', 'shared'}.contains(scope)) {
      throw const ZenoraApiException('Invalid pin target or scope.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_pin.php',
      data: FormData.fromMap(<String, dynamic>{
        'message_id': messageId,
        'scope': scope,
        'notify_members': notifyMembers ? 1 : 0,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_PIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> unpinMessage({
    required int pinId,
    required int roomId,
  }) async {
    if (pinId <= 0 || roomId <= 0) {
      throw const ZenoraApiException('Invalid pin identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_unpin.php',
      data: FormData.fromMap(<String, dynamic>{
        'pin_id': pinId,
        'room_id': roomId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_UNPIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Toggles the current user's reaction using Zenora Web's CSRF/session contract.
  /// The server decides whether the tap adds, changes or removes the reaction.
  Future<Map<String, dynamic>> toggleMessageReaction({
    required int messageId,
    required String emoji,
  }) async {
    final normalizedEmoji = emoji.trim();
    if (messageId <= 0 || normalizedEmoji.isEmpty) {
      throw const ZenoraApiException('INVALID_REACTION_REQUEST', 422);
    }
    final payload = await postRoomManagementForm(
      'message_react.php',
      <String, dynamic>{
        'message_id': messageId,
        'emoji': normalizedEmoji,
      },
    );
    final responseMessageId =
        int.tryParse((payload['message_id'] ?? '').toString()) ?? 0;
    if (responseMessageId != messageId || payload['reactions'] is! List) {
      throw const ZenoraApiException('REACTION_RESPONSE_MISMATCH', 502);
    }
    return payload;
  }

  /// Loads the existing Zenora reaction-details contract. Channel and
  /// channel-mirror privacy rules remain authoritative on the server.
  Future<Map<String, dynamic>> fetchMessageReactionDetails({
    required int messageId,
    String emoji = '',
    int limit = 30,
    String? cursor,
  }) async {
    if (messageId <= 0 || limit < 1 || limit > 50) {
      throw const ZenoraApiException('INVALID_REACTION_DETAILS_QUERY', 422);
    }
    final normalizedEmoji = emoji.trim();
    final normalizedCursor = (cursor ?? '').trim();
    final response = await dio.get(
      'message_reaction_details.php',
      queryParameters: <String, dynamic>{
        'message_id': messageId,
        'limit': limit,
        if (normalizedEmoji.isNotEmpty) 'emoji': normalizedEmoji,
        if (normalizedCursor.isNotEmpty) 'cursor': normalizedCursor,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true ||
        int.tryParse((payload['message_id'] ?? '').toString()) != messageId ||
        payload['groups'] is! List ||
        payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_REACTION_DETAILS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Reads room-scoped message mutation events. Personal DM pins are filtered
  /// by the server and only returned to the account that created them.
  Future<Map<String, dynamic>> fetchMessageMutationEvents({
    required int roomId,
    int afterEventId = 0,
    int limit = 50,
  }) async {
    if (roomId <= 0 || afterEventId < 0 || limit < 1 || limit > 100) {
      throw const ZenoraApiException('Invalid mutation event cursor.', 422);
    }
    final response = await dio.get(
      'message_mutation_events.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'after_event_id': afterEventId,
        'limit': limit,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['events'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_MUTATION_EVENTS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }


  /// Persistent event and status cursors let the native client resume sync
  /// after process death without replaying the complete conversation history.
  Future<int> loadMutationEventCursor(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('mutation-event-cursor:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMutationEventCursor(String roomId, int cursor) async {
    if (roomId.trim().isEmpty || cursor < 0) return;
    await _sessionBox.put('mutation-event-cursor:$roomId', cursor.toString());
  }

  Future<int> loadMessageSyncWatermark(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('message-sync-watermark:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMessageSyncWatermark(String roomId, int unixSeconds) async {
    if (roomId.trim().isEmpty || unixSeconds <= 0) return;
    await _sessionBox.put('message-sync-watermark:$roomId', unixSeconds.toString());
  }

  /// Typing uses Zenora's existing PHP endpoints, cookie session and CSRF.
  Future<Map<String, dynamic>> updateTypingState({
    required int roomId,
    required bool isTyping,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'typing_update.php',
      data: FormData.fromMap({
        'room_id': roomId,
        'is_typing': isTyping ? 1 : 0,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchTypingStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'typing_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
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
    _avatarBytesCache.clear();
    _reactionAvatarBytesCache.clear();
    _pendingCookieWrite = false;
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
      _clearSessionPending = false;
      _cookiesLoaded = true;
    } else {
      _clearSessionPending = true;
      _cookiesLoaded = false;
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
    if (owner._isTrustedZenoraUri(options.uri)) {
      await owner._ensureCookiesLoaded();
      final cookie = owner._cookieHeader();
      if (cookie.isNotEmpty) {
        options.headers['Cookie'] = cookie;
      }
    } else {
      options.headers.remove('Cookie');
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(
      response.headers.map['set-cookie'] ?? const [],
      sourceUri: response.requestOptions.uri,
    );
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
        sourceUri: response.requestOptions.uri,
      );
    }
    handler.next(err);
  }
}
, caseSensitive: false)
            .hasMatch(token)) {
      throw const ZenoraApiException('INVALID_STICKER', 422);
    }

    var csrf = await _getSavedCsrf();
    if (csrf.isEmpty) csrf = await getCsrfToken();
    final response = await dio.post(
      'message_send.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'body': '',
        'sticker': token,
        'reply_to_id': replyToId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['message'] is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'STICKER_SEND_FAILED').toString(),
        response.statusCode ?? 502,
      );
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
    int? visibleFromId,
    int? visibleToId,
  }) async {
    if (roomId <= 0 || lastReadId < 0) {
      throw const ZenoraApiException('Invalid read cursor.', 422);
    }
    if ((visibleFromId == null) != (visibleToId == null) ||
        (visibleFromId != null &&
            (visibleFromId <= 0 ||
                visibleToId! < visibleFromId ||
                visibleToId != lastReadId))) {
      throw const ZenoraApiException('Invalid visible read range.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException('Your ZenoraChat session needs to be refreshed. Please sign in again.', 401);
    }
    final response = await dio.post(
      'room_read.php',
      data: FormData.fromMap(<String, dynamic>{
        'room_id': roomId,
        'last_read_id': lastReadId,
        if (visibleFromId != null) 'visible_from_id': visibleFromId,
        if (visibleToId != null) 'visible_to_id': visibleToId,
      }),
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

  Future<Map<String, dynamic>> fetchMentionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MENTION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchReactionNotificationStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'reaction_mentions_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'REACTION_NOTIFICATION_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<void> markMentionNotificationRead({
    required int roomId,
    required int mentionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'mentions_read.php',
      roomId: roomId,
      notificationField: 'mention_id',
      notificationId: mentionId,
    );
  }

  Future<void> markReactionNotificationRead({
    required int roomId,
    required int reactionId,
  }) async {
    await _markSingleGroupNotificationRead(
      endpoint: 'reaction_mentions_read.php',
      roomId: roomId,
      notificationField: 'reaction_id',
      notificationId: reactionId,
    );
  }

  Future<void> _markSingleGroupNotificationRead({
    required String endpoint,
    required int roomId,
    required String notificationField,
    required int notificationId,
  }) async {
    if (roomId <= 0 || notificationId <= 0) {
      throw const ZenoraApiException('Invalid notification identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await _postGroupNotificationRead(
      endpoint: endpoint,
      roomId: roomId,
      notificationId: notificationId,
      notificationField: notificationField,
      csrf: csrf,
    );
  }

  /// The range-based method is retained for compatibility with any explicit
  /// bulk-read caller. Chat viewport sync must not call it: notification
  /// cursors advance only after an explicit notification jump.
  Future<void> markGroupChatNotificationsRead({
    required int roomId,
    required int maxMessageId,
  }) async {
    if (roomId <= 0 || maxMessageId <= 0) {
      throw const ZenoraApiException('Invalid group notification cursor.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    await Future.wait<void>(<Future<void>>[
      _postGroupNotificationRead(
        endpoint: 'mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
      _postGroupNotificationRead(
        endpoint: 'reaction_mentions_read.php',
        roomId: roomId,
        maxMessageId: maxMessageId,
        csrf: csrf,
      ),
    ]);
  }
  Future<void> _postGroupNotificationRead({
    required String endpoint,
    required int roomId,
    int? maxMessageId,
    int? notificationId,
    String? notificationField,
    required String csrf,
  }) async {
    final fields = <String, dynamic>{'room_id': roomId};
    if (maxMessageId != null && maxMessageId > 0) {
      fields['max_message_id'] = maxMessageId;
    } else if (notificationId != null &&
        notificationId > 0 &&
        notificationField != null &&
        notificationField.isNotEmpty) {
      fields[notificationField] = notificationId;
    } else {
      throw const ZenoraApiException('Invalid notification read cursor.', 422);
    }
    final response = await dio.post(
      endpoint,
      data: FormData.fromMap(fields),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_NOTIFICATION_READ_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
  }

  /// Resolves an invitation token with the same authenticated PHP session used by Web.
  /// The server deliberately returns only the room details needed by an invite landing.
  Future<Map<String, dynamic>> resolveRoomInvite({
    required String token,
  }) async {
    final normalized = token.trim();
    if (!RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(normalized)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'room_invite_resolve.php',
        queryParameters: <String, dynamic>{'token': normalized},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final room = _asStringMap(payload['room']);
      if (payload['ok'] != true ||
          room.isEmpty ||
          _positiveInt(room['id']) <= 0 ||
          !const <String>{'group', 'channel'}.contains(
            (room['type'] ?? '').toString().toLowerCase(),
          )) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      return room;
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_INVITE_RESOLVE_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Finds one public group/channel by its public username. Exact matching is
  /// required; a partial search result must never open a different room.
  Future<Map<String, dynamic>> searchPublicRoomByUsername({
    required String username,
  }) async {
    final normalized = username.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
    if (!RegExp(r'^[a-z][a-z0-9_]{3,31}$').hasMatch(normalized) ||
        normalized.endsWith('_')) {
      throw const ZenoraApiException('ROOM_USERNAME_INVALID', 422);
    }
    try {
      final response = await dio.get(
        'search.php',
        queryParameters: <String, dynamic>{
          'q': normalized,
          'scope': 'rooms',
          'limit': 30,
        },
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _asStringMap(response.data);
      final results = _asStringMap(payload['results']);
      final rawRooms = results['rooms'];
      if (payload['ok'] != true || rawRooms is! List) {
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
          response.statusCode ?? 502,
        );
      }
      for (final raw in rawRooms) {
        final room = _asStringMap(raw);
        final returnedUsername = (room['room_chat_id'] ?? '')
            .toString().trim().replaceFirst(RegExp(r'^@'), '').toLowerCase();
        if (returnedUsername == normalized &&
            _positiveInt(room['id']) > 0 &&
            const <String>{'group', 'channel'}.contains(
              (room['type'] ?? '').toString().toLowerCase(),
            )) {
          return room;
        }
      }
      throw const ZenoraApiException('ROOM_NOT_FOUND', 404);
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_SEARCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
  }

  /// Joins a public room or uses a private invite token. The API remains the
  /// authority for bans, token limits, approval requests and duplicate joins.
  Future<Map<String, dynamic>> joinRoom({
    required int roomId,
    String inviteToken = '',
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('ROOM_ID_REQUIRED', 422);
    }
    final token = inviteToken.trim();
    if (token.isNotEmpty &&
        !RegExp(r'^[a-f0-9]{48}$', caseSensitive: false).hasMatch(token)) {
      throw const ZenoraApiException('INVITE_TOKEN_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_join.php',
      <String, dynamic>{
        'room_id': roomId,
        if (token.isNotEmpty) 'invite_token': token,
      },
    );
  }

  static int _positiveInt(dynamic value) {
    final parsed = int.tryParse((value ?? '').toString()) ?? 0;
    return parsed > 0 ? parsed : 0;
  }

  /// Loads the server-authoritative management profile for a group or channel.
  /// The response is deliberately fetched on demand so stale room-list snapshots
  /// never grant or deny management access.
  Future<Map<String, dynamic>> fetchRoomProfile({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    Response<dynamic> response;
    try {
      response = await dio.get(
        'room_profile_get.php',
        queryParameters: <String, dynamic>{'room_id': roomId},
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
    } on DioException catch (error) {
      final payload = _asStringMap(error.response?.data);
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        error.response?.statusCode ?? 502,
      );
    }
    final payload = _asStringMap(response.data);
    final room = payload['room'];
    if (payload['ok'] != true || room is! Map) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_PROFILE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    final profile = _asStringMap(room);
    final returnedRoomId = int.tryParse((profile['id'] ?? '').toString()) ?? 0;
    final returnedType = (profile['type'] ?? '').toString().toLowerCase();
    if (returnedRoomId != roomId ||
        !const <String>{'group', 'channel'}.contains(returnedType)) {
      throw const ZenoraApiException('ROOM_PROFILE_RESPONSE_MISMATCH', 502);
    }
    return profile;
  }

  /// Persists the existing profile fields through the same endpoint used by
  /// ZenoraChat Web. A caller must supply the currently stored public chat ID
  /// when the room is public; bio and chat ID can be preserved without adding
  /// new native controls to the existing Telware screen.
  Future<Map<String, dynamic>> updateRoomProfile({
    required int roomId,
    required String name,
    required String chatId,
    required String bio,
    File? avatar,
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    if (roomId <= 0 || name.trim().isEmpty) {
      throw const ZenoraApiException('ROOM_ID_AND_NAME_REQUIRED', 422);
    }
    final fields = <String, dynamic>{
      'room_id': roomId,
      'name': name.trim(),
      'chat_id': chatId.trim().replaceFirst(RegExp(r'^@'), ''),
      'bio': bio.trim(),
    };
    if (avatar != null) {
      if (!await avatar.exists()) {
        throw const ZenoraApiException('AVATAR_FILE_NOT_FOUND', 404);
      }
      final filename = avatar.uri.pathSegments.isNotEmpty
          ? avatar.uri.pathSegments.last
          : 'room-avatar.jpg';
      fields['avatar'] = await MultipartFile.fromFile(
        avatar.path,
        filename: filename,
      );
    }
    return postRoomManagementForm(
      'room_profile_update.php',
      fields,
      onSendProgress: onSendProgress,
    );
  }

  /// Updates public/private visibility using Zenora's owner-authorized API.
  /// The response is checked before the UI is allowed to present the change as
  /// saved; the Web endpoint remains the final authority for uniqueness.
  Future<Map<String, dynamic>> updateRoomVisibility({
    required int roomId,
    required String visibility,
    required String chatId,
  }) async {
    final normalized = visibility.trim().toLowerCase();
    if (roomId <= 0 || !const {'public', 'private'}.contains(normalized)) {
      throw const ZenoraApiException('ROOM_VISIBILITY_INVALID', 422);
    }
    final expectedChatId = normalized == 'public'
        ? chatId.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase()
        : '';
    if (normalized == 'public' && expectedChatId.isEmpty) {
      throw const ZenoraApiException('PUBLIC_USERNAME_REQUIRED', 422);
    }

    final response = await postRoomManagementForm(
      'room_visibility_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'visibility': normalized,
        'chat_id': expectedChatId,
      },
    );
    final responseRoomId =
        int.tryParse((response['room_id'] ?? '').toString()) ?? 0;
    final savedVisibility =
        (response['visibility'] ?? '').toString().trim().toLowerCase();
    final savedChatId =
        (response['chat_id'] ?? '').toString().trim().toLowerCase();
    final usernameEnabled = response['username_enabled'] == true ||
        response['username_enabled'].toString().trim() == '1';
    if (responseRoomId != roomId ||
        savedVisibility != normalized ||
        savedChatId != expectedChatId ||
        usernameEnabled != (normalized == 'public')) {
      throw const ZenoraApiException('SERVER_STATE_MISMATCH', 502);
    }
    return response;
  }

  /// Updates the existing group message policy through the web API.
  Future<Map<String, dynamic>> updateRoomChatPermissions({
    required int roomId,
    required Map<String, int> permissions,
  }) async {
    if (roomId <= 0 || permissions.isEmpty) {
      throw const ZenoraApiException('ROOM_PERMISSION_UPDATE_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{'room_id': roomId, ...permissions},
    );
  }

  /// Persists reaction availability and the room emoji allowlist for
  /// both groups and channels. The PHP endpoint validates room ownership,
  /// emoji validity, uniqueness and the 64-item server limit.
  Future<Map<String, dynamic>> updateRoomReactionSettings({
    required int roomId,
    required bool enabled,
    required List<String> allowedEmojis,
  }) async {
    final normalized = <String>[];
    for (final rawEmoji in allowedEmojis) {
      final emoji = rawEmoji.trim();
      if (emoji.isEmpty || normalized.contains(emoji)) continue;
      normalized.add(emoji);
    }
    if (roomId <= 0 || normalized.length > 64) {
      throw const ZenoraApiException('ROOM_REACTION_SETTINGS_INVALID', 422);
    }
    return postRoomManagementForm(
      'room_chat_permissions_update.php',
      <String, dynamic>{
        'room_id': roomId,
        'allow_reactions': enabled ? 1 : 0,
        // The server interprets an empty array as "all emojis".
        'reaction_emoji_allowlist': jsonEncode(normalized),
      },
    );
  }

  /// Shared cookie-session + CSRF form transport for room-management APIs.
  /// Profile, visibility, permissions and invite-link mutations all use this
  /// one transport. A 419 refreshes the token and retries exactly once.
  Future<Map<String, dynamic>> postRoomManagementForm(
    String endpoint,
    Map<String, dynamic> fields, {
    void Function(int sentBytes, int totalBytes)? onSendProgress,
  }) async {
    Future<Response<dynamic>> send(String csrf) {
      return dio.post(
        endpoint,
        data: FormData.fromMap(<String, dynamic>{...fields, 'csrf': csrf}),
        options: Options(
          headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType,
        ),
        onSendProgress: onSendProgress,
      );
    }

    var csrf = await getCsrfToken();
    late Response<dynamic> response;
    try {
      response = await send(csrf);
    } on DioException catch (error) {
      if (error.response?.statusCode != 419) {
        final payload = _asStringMap(error.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          error.response?.statusCode ?? 502,
        );
      }
      csrf = await getCsrfToken(forceRefresh: true);
      try {
        response = await send(csrf);
      } on DioException catch (retryError) {
        final payload = _asStringMap(retryError.response?.data);
        throw ZenoraApiException(
          (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
          retryError.response?.statusCode ?? 502,
        );
      }
    }

    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'ROOM_MANAGEMENT_REQUEST_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Runs one server-authoritative multi-chat operation through the same
  /// endpoint used by ZenoraChat Web. Requests use the existing cookie session
  /// and CSRF form transport; no parallel Telware API is involved.
  Future<Map<String, dynamic>> bulkChatAction({
    required String action,
    required List<int> roomIds,
    required String operationId,
    Map<String, String> deleteScopes = const <String, String>{},
  }) async {
    const allowedActions = <String>{'delete', 'pin', 'unpin', 'mute', 'unmute', 'archive', 'unarchive', 'unarchive_restore', 'move_pin_top'};
    final ids = roomIds.toSet().toList(growable: false);
    if (!allowedActions.contains(action) ||
        ids.isEmpty ||
        ids.length > 500 ||
        ids.any((id) => id <= 0) ||
        operationId.trim().isEmpty) {
      throw const ZenoraApiException('INVALID_BULK_CHAT_ACTION', 422);
    }

    final fields = <String, dynamic>{
      'action': action,
      'room_ids': jsonEncode(ids),
      'operation_id': operationId.trim(),
    };

    if (action == 'delete') {
      final idSet = ids.map((id) => id.toString()).toSet();
      if (deleteScopes.keys.any((id) => !idSet.contains(id))) {
        throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
      }
      final normalizedScopes = <String, String>{};
      for (final id in ids) {
        final scope = deleteScopes[id.toString()] ?? 'me';
        if (!const <String>{'me', 'both'}.contains(scope)) {
          throw const ZenoraApiException('INVALID_DELETE_SCOPE', 422);
        }
        normalizedScopes[id.toString()] = scope;
      }
      fields['delete_scopes'] = jsonEncode(normalizedScopes);
    } else if (deleteScopes.isNotEmpty) {
      throw const ZenoraApiException('DELETE_SCOPE_NOT_ALLOWED', 422);
    }

    if (action == 'mute') {
      // Match the current Web client: mute indefinitely unless a duration
      // picker is introduced as a separate, explicitly requested feature.
      fields['mute_seconds'] = 0;
    }

    return postRoomManagementForm('chat_bulk_action.php', fields);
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



  Future<Map<String, dynamic>> fetchParticipants({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    await _ensureCookiesLoaded();
    final response = await dio.get(
      'participants.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PARTICIPANTS_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupReadStates({
    required int roomId,
    required int fromMessageId,
    required int toMessageId,
  }) async {
    if (roomId <= 0 || fromMessageId <= 0 || toMessageId < fromMessageId) {
      throw const ZenoraApiException('Invalid group read-state window.', 422);
    }
    final response = await dio.get(
      'messages_fetch.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'direction': 'older',
        'limit': 1,
        'include_group_read_state': 1,
        'read_state_from_id': fromMessageId,
        'read_state_to_id': toMessageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['group_read_states'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_READ_STATE_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchGroupMessageReaders({
    required int roomId,
    required int messageId,
  }) async {
    if (roomId <= 0 || messageId <= 0) {
      throw const ZenoraApiException('Invalid group message identifier.', 422);
    }
    final response = await dio.get(
      'group_message_readers.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'message_id': messageId,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'GROUP_MESSAGE_READERS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Fetches the canonical pin list for a room from Zenora. This is the
  /// source of truth for both the active pin banner and the existing pin list.
  Future<Map<String, dynamic>> fetchPinnedMessages({required int roomId}) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'pinned_messages_list.php',
      queryParameters: <String, dynamic>{'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['pinned_messages'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PINNED_MESSAGES_FETCH_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Resolves the current user's scope options and existing pins for a message.
  Future<Map<String, dynamic>> fetchMessagePinContext({
    required int messageId,
  }) async {
    if (messageId <= 0) {
      throw const ZenoraApiException('Invalid message identifier.', 422);
    }
    final response = await dio.get(
      'message_pin_context.php',
      queryParameters: <String, dynamic>{'message_id': messageId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'PIN_CONTEXT_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> pinMessage({
    required int messageId,
    required String scope,
    bool notifyMembers = true,
  }) async {
    if (messageId <= 0 || !const <String>{'both', 'me', 'shared'}.contains(scope)) {
      throw const ZenoraApiException('Invalid pin target or scope.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_pin.php',
      data: FormData.fromMap(<String, dynamic>{
        'message_id': messageId,
        'scope': scope,
        'notify_members': notifyMembers ? 1 : 0,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_PIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> unpinMessage({
    required int pinId,
    required int roomId,
  }) async {
    if (pinId <= 0 || roomId <= 0) {
      throw const ZenoraApiException('Invalid pin identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'message_unpin.php',
      data: FormData.fromMap(<String, dynamic>{
        'pin_id': pinId,
        'room_id': roomId,
      }),
      options: _zenoraCsrfFormOptions(csrf),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_UNPIN_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Toggles the current user's reaction using Zenora Web's CSRF/session contract.
  /// The server decides whether the tap adds, changes or removes the reaction.
  Future<Map<String, dynamic>> toggleMessageReaction({
    required int messageId,
    required String emoji,
  }) async {
    final normalizedEmoji = emoji.trim();
    if (messageId <= 0 || normalizedEmoji.isEmpty) {
      throw const ZenoraApiException('INVALID_REACTION_REQUEST', 422);
    }
    final payload = await postRoomManagementForm(
      'message_react.php',
      <String, dynamic>{
        'message_id': messageId,
        'emoji': normalizedEmoji,
      },
    );
    final responseMessageId =
        int.tryParse((payload['message_id'] ?? '').toString()) ?? 0;
    if (responseMessageId != messageId || payload['reactions'] is! List) {
      throw const ZenoraApiException('REACTION_RESPONSE_MISMATCH', 502);
    }
    return payload;
  }

  /// Loads the existing Zenora reaction-details contract. Channel and
  /// channel-mirror privacy rules remain authoritative on the server.
  Future<Map<String, dynamic>> fetchMessageReactionDetails({
    required int messageId,
    String emoji = '',
    int limit = 30,
    String? cursor,
  }) async {
    if (messageId <= 0 || limit < 1 || limit > 50) {
      throw const ZenoraApiException('INVALID_REACTION_DETAILS_QUERY', 422);
    }
    final normalizedEmoji = emoji.trim();
    final normalizedCursor = (cursor ?? '').trim();
    final response = await dio.get(
      'message_reaction_details.php',
      queryParameters: <String, dynamic>{
        'message_id': messageId,
        'limit': limit,
        if (normalizedEmoji.isNotEmpty) 'emoji': normalizedEmoji,
        if (normalizedCursor.isNotEmpty) 'cursor': normalizedCursor,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true ||
        int.tryParse((payload['message_id'] ?? '').toString()) != messageId ||
        payload['groups'] is! List ||
        payload['users'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_REACTION_DETAILS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  /// Reads room-scoped message mutation events. Personal DM pins are filtered
  /// by the server and only returned to the account that created them.
  Future<Map<String, dynamic>> fetchMessageMutationEvents({
    required int roomId,
    int afterEventId = 0,
    int limit = 50,
  }) async {
    if (roomId <= 0 || afterEventId < 0 || limit < 1 || limit > 100) {
      throw const ZenoraApiException('Invalid mutation event cursor.', 422);
    }
    final response = await dio.get(
      'message_mutation_events.php',
      queryParameters: <String, dynamic>{
        'room_id': roomId,
        'after_event_id': afterEventId,
        'limit': limit,
      },
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true || payload['events'] is! List) {
      throw ZenoraApiException(
        (payload['error'] ?? 'MESSAGE_MUTATION_EVENTS_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }


  /// Persistent event and status cursors let the native client resume sync
  /// after process death without replaying the complete conversation history.
  Future<int> loadMutationEventCursor(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('mutation-event-cursor:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMutationEventCursor(String roomId, int cursor) async {
    if (roomId.trim().isEmpty || cursor < 0) return;
    await _sessionBox.put('mutation-event-cursor:$roomId', cursor.toString());
  }

  Future<int> loadMessageSyncWatermark(String roomId) async {
    await _ensureCookiesLoaded();
    return int.tryParse(_sessionBox.get('message-sync-watermark:$roomId') ?? '') ?? 0;
  }

  Future<void> saveMessageSyncWatermark(String roomId, int unixSeconds) async {
    if (roomId.trim().isEmpty || unixSeconds <= 0) return;
    await _sessionBox.put('message-sync-watermark:$roomId', unixSeconds.toString());
  }

  /// Typing uses Zenora's existing PHP endpoints, cookie session and CSRF.
  Future<Map<String, dynamic>> updateTypingState({
    required int roomId,
    required bool isTyping,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final csrf = await _getSavedCsrf();
    if (csrf.isEmpty) {
      throw const ZenoraApiException(
        'Your ZenoraChat session needs to be refreshed. Please sign in again.',
        401,
      );
    }
    final response = await dio.post(
      'typing_update.php',
      data: FormData.fromMap({
        'room_id': roomId,
        'is_typing': isTyping ? 1 : 0,
      }),
      options: Options(
        headers: {'X-CSRF-Token': csrf},
        contentType: Headers.multipartFormDataContentType,
      ),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_UPDATE_FAILED').toString(),
        response.statusCode ?? 502,
      );
    }
    return payload;
  }

  Future<Map<String, dynamic>> fetchTypingStatus({
    required int roomId,
  }) async {
    if (roomId <= 0) {
      throw const ZenoraApiException('Invalid conversation identifier.', 422);
    }
    final response = await dio.get(
      'typing_status.php',
      queryParameters: {'room_id': roomId},
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _asStringMap(response.data);
    if (payload['ok'] != true) {
      throw ZenoraApiException(
        (payload['error'] ?? 'TYPING_STATUS_FAILED').toString(),
        response.statusCode ?? 502,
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
    _avatarBytesCache.clear();
    _reactionAvatarBytesCache.clear();
    _pendingCookieWrite = false;
    if (Hive.isBoxOpen('zenora-session')) {
      await _sessionBox.delete('cookies');
      await _sessionBox.delete('csrf');
      _clearSessionPending = false;
      _cookiesLoaded = true;
    } else {
      _clearSessionPending = true;
      _cookiesLoaded = false;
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
    if (owner._isTrustedZenoraUri(options.uri)) {
      await owner._ensureCookiesLoaded();
      final cookie = owner._cookieHeader();
      if (cookie.isNotEmpty) {
        options.headers['Cookie'] = cookie;
      }
    } else {
      options.headers.remove('Cookie');
    }
    handler.next(options);
  }

  @override
  void onResponse(
    Response response,
    ResponseInterceptorHandler handler,
  ) async {
    await owner._captureCookies(
      response.headers.map['set-cookie'] ?? const [],
      sourceUri: response.requestOptions.uri,
    );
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
        sourceUri: response.requestOptions.uri,
      );
    }
    handler.next(err);
  }
}
