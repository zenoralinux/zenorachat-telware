import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/features/contacts/models/zenora_contact_model.dart';
import 'package:telware_cross_platform/features/contacts/utils/contact_delete_batches.dart';

class ZenoraContactsRepository {
  ZenoraContactsRepository._();

  static final ZenoraContactsRepository instance =
      ZenoraContactsRepository._();

  final ZenoraApiClient _api = ZenoraApiClient.instance;
  List<ZenoraContact>? _contactsCache;
  DateTime? _contactsCacheAt;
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

  void invalidateCache() {
    _contactsCache = null;
    _contactsCacheAt = null;
  }

  Future<List<ZenoraContact>> fetchContacts({
    bool forceRefresh = false,
  }) async {
    final cached = _contactsCache;
    final cachedAt = _contactsCacheAt;
    if (!forceRefresh &&
        cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _cacheLifetime) {
      return List<ZenoraContact>.unmodifiable(cached);
    }

    final response = await _api.dio.get(
      'contacts_list.php',
      options: Options(headers: const {'Cache-Control': 'no-cache'}),
    );
    final payload = _map(response.data);
    if (payload['ok'] != true) {
      throw _apiError(payload, response.statusCode, 'CONTACTS_FETCH_FAILED');
    }

    final contacts = _list(payload['contacts'])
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
    _contactsCache = contacts;
    _contactsCacheAt = DateTime.now();
    return List<ZenoraContact>.unmodifiable(contacts);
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
    return _list(results['users'])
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
    bool isBot = false,
  }) async {
    _validateUserId(userId);
    if (ZenoraContact.accountTypeForIdentity(
          username: username,
          chatId: chatId,
          accountType: accountType,
          isBot: isBot,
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
