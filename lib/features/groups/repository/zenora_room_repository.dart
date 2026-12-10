import 'dart:io';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';

/// The sole transport adapter for native group/channel creation.
/// It uses Zenora's PHP cookie session and CSRF contract, never Telware's
/// legacy Socket.IO room-creation events.
class ZenoraRoomRepository {
  ZenoraRoomRepository(this._client);
  final ZenoraApiClient _client;

  Future<Map<String, dynamic>> createRoom({
    required String type,
    required String name,
    required List<String> userIds,
    required String clientRequestId,
    String visibility = 'private',
    String chatId = '',
    String roomBio = '',
    File? avatar,
  }) async {
    if (!RegExp(r'^[a-fA-F0-9]{32}$').hasMatch(clientRequestId)) {
      throw const ZenoraApiException('Invalid room creation request key.', 422);
    }
    final normalizedType = type.trim().toLowerCase();
    final normalizedVisibility = visibility.trim().toLowerCase();
    if (!const {'group', 'channel'}.contains(normalizedType) ||
        !const {'public', 'private'}.contains(normalizedVisibility)) {
      throw const ZenoraApiException('Invalid room type or visibility.', 422);
    }
    Future<Response<dynamic>> send(String csrf) async {
      final fields = <String, dynamic>{
        'type': normalizedType,
        'name': name.trim(),
        'visibility': normalizedVisibility,
        'chat_id': normalizedVisibility == 'public'
            ? chatId.trim().replaceFirst(RegExp(r'^@'), '')
            : '',
        'room_bio': roomBio.trim(),
        'user_ids': jsonEncode(userIds.map((id) => int.tryParse(id))
            .whereType<int>().where((id) => id > 0).toSet().toList()),
        'client_request_id': clientRequestId,
        'csrf': csrf,
      };
      if (avatar != null && await avatar.exists()) {
        final filename = avatar.path.split(Platform.pathSeparator).last;
        fields['avatar'] = await MultipartFile.fromFile(avatar.path, filename: filename);
      }
      return _client.dio.post('room_create.php',
        data: FormData.fromMap(fields),
        options: Options(headers: {'X-CSRF-Token': csrf},
          contentType: Headers.multipartFormDataContentType),
      );
    }
    var csrf = await _client.getCsrfToken();
    Response<dynamic> response;
    try {
      response = await send(csrf);
    } on DioException catch (error) {
      if (error.response?.statusCode != 419) rethrow;
      csrf = await _client.getCsrfToken(forceRefresh: true);
      response = await send(csrf);
    }
    final payload = _asMap(response.data);
    final id = int.tryParse((payload['id'] ?? '').toString()) ?? 0;
    if (payload['ok'] != true || id <= 0) {
      throw ZenoraApiException((payload['error'] ?? 'ROOM_CREATE_FAILED').toString(),
        response.statusCode ?? 502);
    }
    return payload;
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return value.map((key, item) => MapEntry(key.toString(), item));
    return <String, dynamic>{};
  }
}