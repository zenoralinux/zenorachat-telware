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
        headers: const {'Accept': 'application/json'},
      ),
    );
    dio.interceptors.add(_ZenoraCookieInterceptor(this));
  }

  static final ZenoraApiClient instance = ZenoraApiClient._();
  // Keep the most recent protected profile thumbnails in memory. Futures are
  // cached as well, so concurrent message rows share the same in-flight fetch.
  static final Map<String, Future<Uint8List?>> _avatarBytesCache =
      <String, Future<Uint8List?>>{};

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

  /// Converts a legacy avatar path (or an already-hydrated avatar URL) into
  /// Zenora's authenticated thumbnail endpoint. Only same-origin profile
  /// images are accepted; cookies are never sent to an arbitrary host.
  String avatarThumbnailUrl(dynamic rawAvatarPath) {
    final raw = (rawAvatarPath ?? '').toString().trim();
    if (raw.isEmpty) return '';

    final resolved = resolvePublicUrl(raw);
    final uri = Uri.tryParse(resolved);
    final webUri = Uri.parse(webBaseUrl);
    if (uri == null || !uri.hasScheme || uri.origin != webUri.origin) return '';

    final queryFilename =
        uri.queryParameters['file'] ?? uri.queryParameters['path'] ?? '';
    final pathFilename =
        uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    final filename = (queryFilename.isNotEmpty ? queryFilename : pathFilename)
        .split('/')
        .last
        .trim();
    final safeName = RegExp(r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,179}');
    final safeMatch = safeName.matchAsPrefix(filename);
    final hashedName = RegExp(r'^[a-fA-F0-9]{32}(?:\\.[A-Za-z0-9]{1,10})?');
    final hashedMatch = hashedName.matchAsPrefix(filename);
    final isSafeName = safeMatch != null && safeMatch.group(0) == filename;
    final isHashedName = hashedMatch != null && hashedMatch.group(0) == filename;
    if (filename.isEmpty || filename.contains('..') || (!isSafeName && !isHashedName)) {
      return '';
    }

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
      queryParameters: <String, String>{'file': filename, 'v': '3'},
    ).toString();
  }

  /// Loads a protected Zenora profile thumbnail using the app's PHP session.
  /// A per-URL future cache prevents duplicate downloads while many message
  /// rows are being built. Failed requests are evicted and can be retried.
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'photo',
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'video',
          'media_duration': durationSeconds.clamp(0, 86400),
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
    _avatarBytesCache.clear();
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
);
    final hashedName = RegExp(r'^[a-fA-F0-9]{32}(?:\.[A-Za-z0-9]{1,10})?  Future<Map<String, dynamic>> login({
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'photo',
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'video',
          'media_duration': durationSeconds.clamp(0, 86400),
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
);
    if (filename.isEmpty ||
        filename.contains('..') ||
        (!safeName.hasMatch(filename) && !hashedName.hasMatch(filename))) {
      return '';
    }

    final extension = filename.contains('.')
        ? filename.substring(filename.lastIndexOf('.') + 1).toLowerCase()
        : '';
    const allowedExtensions = <String>{
      'jpg', 'jpeg', 'png', 'gif', 'webp', 'avif', 'bmp',
      'heic', 'heif', 'tif', 'tiff',
    };
    if (extension.isNotEmpty && !allowedExtensions.contains(extension)) return '';
    if (extension.isEmpty && !RegExp(r'^[a-fA-F0-9]{32}  Future<Map<String, dynamic>> login({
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'photo',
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'video',
          'media_duration': durationSeconds.clamp(0, 86400),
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
).hasMatch(filename)) {
      return '';
    }

    final endpoint = Uri.parse(apiBaseUrl).resolve('avatar_thumbnail.php');
    return endpoint.replace(
      queryParameters: <String, String>{'file': filename, 'v': '3'},
    ).toString();
  }

  /// Loads a protected Zenora profile thumbnail using the app's PHP session.
  /// A per-URL future cache prevents duplicate downloads while many message
  /// rows are being built. Failed requests are evicted and can be retried.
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'photo',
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
    CancelToken? cancelToken,
    void Function(int sentBytes, int totalBytes)? onUploadProgress,
  }) async {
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
          'client_message_id': clientMessageId.trim(),
          'upload_id': uploaded['upload_id'],
          'media_kind': 'video',
          'media_duration': durationSeconds.clamp(0, 86400),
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
