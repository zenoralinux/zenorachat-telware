import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';
import 'package:telware_cross_platform/features/contacts/models/zenora_contact_model.dart';
import 'package:telware_cross_platform/features/contacts/utils/contact_delete_batches.dart';

class ZenoraContactsRepository {
  ZenoraContactsRepository._();

  static final ZenoraContactsRepository instance =
      ZenoraContactsRepository._();

  final ZenoraApiClient _api = ZenoraApiClient.instance;
  List<ZenoraContact>? _contactsCache;
  DateTime? _contactsCacheAt;
  String? _contactsCacheScope;
  static const Duration _cacheLifetime = Duration(seconds: 45);

  Map<String, dynamic> _map(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) {
      return value.map((key, item) => MapEntry(key.toString(), item));
    }
    return <String, dynamic>{};
  }

  List<dynamic> _list(dynamic value) =>
      value is List ? value : const <dynamic>[];

  String _string(dynamic value) => value == null ? '' : value.toString();

  ZenoraApiException _apiError(
    Map<String, dynamic> payload,
    int? statusCode,
    String fallback,
  ) {
    final message = _string(payload['error']).trim();
    return ZenoraApiException(
      message.isEmpty ? fallback : message,
      statusCode ?? 502,
    );
  }

  Future<File> _offlineCacheFile(String key) async {
    final scope = await _api.offlineCacheScope();
    final support = await getApplicationSupportDirectory();
    final directory = Directory('${support.path}/zenora-offline/contacts');
    await directory.create(recursive: true);
    return File('${directory.path}/$key-$scope.json');
  }

  Future<Map<String, dynamic>?> _readOfflineMap(String key) async {
    try {
      final file = await _offlineCacheFile(key);
      if (!await file.exists() || await file.length() <= 0) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return decoded.map((key, value) => MapEntry(key.toString(), value));
    } catch (error) {
      debugPrint('Zenora contacts offline cache read failed: $error');
      return null;
    }
  }

  Future<void> _writeOfflineMap(
    String key,
    Map<String, dynamic> payload,
  ) async {
    try {
      final file = await _offlineCacheFile(key);
      final temporary = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.part',
      );
      await temporary.writeAsString(jsonEncode(payload), flush: true);
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
      await pruneZenoraDiskCache(
        directory: file.parent,
        maxBytes: 64 * 1024 * 1024,
        keepPath: file.path,
      );
    } catch (error) {
      debugPrint('Zenora contacts offline cache write failed: $error');
    }
  }

  Future<void> _deleteOfflineIndexes() async {
    try {
      final scope = await _api.offlineCacheScope();
      final support = await getApplicationSupportDirectory();
      final directory = Directory('${support.path}/zenora-offline/contacts');
      if (!await directory.exists()) return;
      await for (final entity in directory.list(followLinks: false)) {
        if (entity is File && entity.path.contains('-$scope.json')) {
          await entity.delete();
        }
      }
    } catch (error) {
      debugPrint('Zenora contacts offline cache invalidation failed: $error');
    }
  }

  List<ZenoraContact> _parseContacts(dynamic raw) {
    return _list(raw)
        .map(_map)
        .map(
          (row) => ZenoraContact.fromMap(
            row,
            resolveAvatar: _api.avatarThumbnailUrl,
          ),
        )
        .where((contact) =>
            contact.userId > 0 && !contact.isReservedSystemAccount)
        .toList(growable: false);
  }

  void invalidateCache() {
    _contactsCache = null;
    _contactsCacheAt = null;
    _contactsCacheScope = null;
    unawaited(_deleteOfflineIndexes());
  }

  Future<List<ZenoraContact>> fetchContacts({
    bool forceRefresh = false,
  }) async {
    final scope = await _api.offlineCacheScope();
    if (_contactsCacheScope != scope) {
      _contactsCache = null;
      _contactsCacheAt = null;
      _contactsCacheScope = scope;
    }
    final cached = _contactsCache;
    final cachedAt = _contactsCacheAt;
    if (!forceRefresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheLifetime) {
      return List<ZenoraContact>.unmodifiable(cached);
    }

    try {
      final response = await _api.dio.get(
        'contacts_list.php',
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true || payload['contacts'] is! List) {
        throw _apiError(payload, response.statusCode, 'CONTACTS_FETCH_FAILED');
      }

      final contacts = _parseContacts(payload['contacts']);
      _contactsCache = contacts;
      _contactsCacheAt = DateTime.now();
      await _writeOfflineMap('directory', payload);
      return List<ZenoraContact>.unmodifiable(contacts);
    } catch (error) {
      final disk = await _readOfflineMap('directory');
      if (disk == null || disk['contacts'] is! List) rethrow;
      final contacts = _parseContacts(disk['contacts']);
      _contactsCache = contacts;
      _contactsCacheAt = DateTime.now();
      debugPrint('Using offline Zenora contacts directory: $error');
      return List<ZenoraContact>.unmodifiable(contacts);
    }
  }

  Future<ZenoraContact?> findContact(
    int userId, {
    bool forceRefresh = false,
  }) async {
    if (userId <= 0) return null;
    final contacts = await fetchContacts(forceRefresh: forceRefresh);
    for (final contact in contacts) {
      if (contact.userId == userId) return contact;
    }
    return null;
  }

  Future<List<ZenoraContact>> searchPeople(
    String query, {
    int limit = 24,
  }) async {
    final normalized = query.trim().replaceFirst(RegExp(r'^@'), '');
    if (normalized.length < 2) return const <ZenoraContact>[];
    final normalizedLimit = limit.clamp(1, 30).toInt();
    final searchKey = zenoraOfflineSearchCacheKey(
      namespace: 'people-search',
      identity: '${normalized.toLowerCase()}|$normalizedLimit',
    );
    try {
      final response = await _api.dio.get(
        'search.php',
        queryParameters: <String, dynamic>{
          'q': normalized,
          'scope': 'people',
          'limit': limit.clamp(1, 30),
        },
        options: Options(headers: const {'Cache-Control': 'no-cache'}),
      );
      final payload = _map(response.data);
      if (payload['ok'] != true) {
        throw _apiError(payload, response.statusCode, 'PEOPLE_SEARCH_FAILED');
      }
      final results = _map(payload['results']);
      final users = _list(results['users']);
      await _writeOfflineMap(searchKey, <String, dynamic>{'users': users});
      return _parseContacts(users);
    } catch (error) {
      final cached = await _readOfflineMap(searchKey);
      if (cached == null || cached['users'] is! List) rethrow;
      debugPrint('Using offline people search results: $error');
      return _parseContacts(cached['users']);
    }
  }

  Future<Map<String, dynamic>> _postForm(
    String endpoint,
    Map<String, dynamic> fields, {
    required String fallbackError,
  }) async {
    Future<Response<dynamic>> send(String token) {
      return _api.dio.post(
        endpoint,
        data: <String, dynamic>{
          ...fields,
          'csrf': token,
        },
        options: Options(
          headers: <String, String>{
            'X-CSRF-Token': token,
            'X-Requested-With': 'XMLHttpRequest',
          },
          contentType: Headers.formUrlEncodedContentType,
          validateStatus: (status) => status != null && status < 500,
        ),
      );
    }

    var csrf = await _api.getCsrfToken();
    var response = await send(csrf);
    var payload = _map(response.data);
    final csrfRejected = response.statusCode == 419 ||
        _string(payload['error']).toUpperCase() == 'CSRF_INVALID';
    if (csrfRejected) {
      csrf = await _api.getCsrfToken(forceRefresh: true);
      response = await send(csrf);
      payload = _map(response.data);
    }
    if ((response.statusCode ?? 500) < 200 ||
        (response.statusCode ?? 500) >= 300 ||
        payload['ok'] != true) {
      throw _apiError(payload, response.statusCode, fallbackError);
    }
    return payload;
  }

  Future<void> addContact(
    int userId,
    String customName, {
    String username = '',
    String chatId = '',
    String accountType = 'user',
  }) async {
    _validateUserId(userId);
    if (ZenoraContact.accountTypeForIdentity(
          username: username,
          chatId: chatId,
          accountType: accountType,
        ) !=
        'user') {
      throw StateError('SYSTEM_ACCOUNT_CANNOT_BE_CONTACT');
    }
    final name = customName.trim();
    if (name.length > 64) {
      throw ArgumentError.value(customName, 'customName', 'Maximum 64 characters.');
    }
    await _postForm(
      'contacts_add.php',
      <String, dynamic>{
        'user_id': userId.toString(),
        'custom_name': name,
      },
      fallbackError: 'CONTACT_ADD_FAILED',
    );
    invalidateCache();
  }

  Future<void> updateContact(int userId, String customName) async {
    _validateUserId(userId);
    final name = customName.trim();
    if (name.length > 64) {
      throw ArgumentError.value(customName, 'customName', 'Maximum 64 characters.');
    }
    await _postForm(
      'contacts_update.php',
      <String, dynamic>{
        'user_id': userId.toString(),
        'custom_name': name,
      },
      fallbackError: 'CONTACT_UPDATE_FAILED',
    );
    invalidateCache();
  }

  Future<int> deleteContacts(Iterable<int> userIds) async {
    final batches = splitContactDeleteBatches(userIds);
    if (batches.isEmpty) return 0;
    var removedCount = 0;
    try {
      for (final batch in batches) {
        final result = await _postForm(
          'contacts_delete.php',
          <String, dynamic>{'user_ids': batch.join(',')},
          fallbackError: 'CONTACT_DELETE_FAILED',
        );
        removedCount += int.tryParse(_string(result['removed_count'])) ?? 0;
      }
      return removedCount;
    } finally {
      // A server-side partial success must never leave the cached directory stale.
      invalidateCache();
    }
  }

  Future<({int importedCount, bool alreadyImported})>
      importPreviousContacts() async {
    final result = await _postForm(
      'contacts_import_previous.php',
      const <String, dynamic>{},
      fallbackError: 'CONTACT_IMPORT_FAILED',
    );
    invalidateCache();
    return (
      importedCount: int.tryParse(_string(result['imported_count'])) ?? 0,
      alreadyImported: result['already_imported'] == true ||
          result['already_imported'] == 1 ||
          result['already_imported'] == '1',
    );
  }

  void _validateUserId(int userId) {
    if (userId <= 0) {
      throw ArgumentError.value(userId, 'userId', 'Must be positive.');
    }
  }
}
