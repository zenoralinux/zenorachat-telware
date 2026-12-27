import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:telware_cross_platform/core/constants/server_constants.dart';
import 'package:telware_cross_platform/core/services/zenora_api_client.dart';
import 'package:telware_cross_platform/core/services/zenora_media_transfer_manager.dart';

String storyMediaCacheKey(String userId, String storyId) {
  final safeUser = userId.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
  final safeStory = storyId.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
  return 'story-' + (safeUser.isEmpty ? 'unknown' : safeUser) +
      '-' + (safeStory.isEmpty ? 'unknown' : safeStory);
}

/// Loads Story bytes through the shared transfer manager when the URL belongs
/// to Zenora. Manual viewing remains independent of the automatic-download
/// policy, but it can join an already-running preloader transfer.
Future<Uint8List?> downloadImage(
  String? url, {
  String? cacheKey,
}) async {
  if (url == null || url.trim().isEmpty) return null;
  var resolvedUrl = url.trim();
  if (!resolvedUrl.startsWith('http')) {
    resolvedUrl = '$API_URL_PICTURES/$resolvedUrl';
  }
  try {
    final uri = Uri.parse(resolvedUrl);
    final zenoraClient = ZenoraApiClient.instance;
    final zenoraOrigin = Uri.parse(zenoraClient.webBaseUrl).origin;
    final protectedUri = Uri.tryParse(resolvedUrl);
    final protectedUrl = protectedUri != null &&
            protectedUri.path.endsWith('/media_download.php')
        ? resolvedUrl
        : zenoraClient.mediaDownloadUrlFromPublicUrl(resolvedUrl);

    if (protectedUrl.isNotEmpty) {
      final protectedUri = Uri.parse(protectedUrl);
      final storedName =
          (protectedUri.queryParameters['path'] ?? '').split('/').last;
      final fileName = storedName.isEmpty ? 'story.jpg' : storedName;
      final resolvedCacheKey = (cacheKey ?? '').trim().isNotEmpty
          ? cacheKey!.trim()
          : 'story-url-' + resolvedUrl.hashCode.toString();
      final path = await ZenoraMediaTransferManager.instance.download(
        url: protectedUrl,
        fileName: fileName,
        cacheKey: resolvedCacheKey,
        owner: 'manual',
      );
      return await File(path).readAsBytes();
    }

    if (uri.hasScheme && uri.origin == zenoraOrigin) {
      // Non-upload Zenora story assets retain the authenticated byte path.
      return await zenoraClient.downloadProtectedBytes(resolvedUrl);
    }
    final response = await http.get(uri);
    if (response.statusCode == 200) return response.bodyBytes;
    if (kDebugMode) {
      debugPrint(
        'Failed to download image. Status code: ${response.statusCode}',
      );
    }
    return null;
  } catch (error) {
    if (kDebugMode) debugPrint('Error downloading image: $error');
    return null;
  }
}

Future<bool> uploadImage(File imageFile, String uploadUrl) async {
  var uri = Uri.parse(uploadUrl);
  var request = http.MultipartRequest('POST', uri);
  var multipartFile = await http.MultipartFile.fromPath(
    'image',
    imageFile.path,
    contentType: MediaType('image', 'jpeg'),
  );
  request.files.add(multipartFile);
  try {
    await request.send();
    return true;
  } catch (e) {
    if (kDebugMode) {
      debugPrint('Error occurred: $e');
    }
    return false;
  }
}


Future<bool> uploadChatImage(File imageFile, String uploadUrl, String sessionToken) async {
  var uri = Uri.parse(uploadUrl);
  var request = http.MultipartRequest('PATCH', uri)
    ..headers['X-Session-Token'] = sessionToken;
  var multipartFile = await http.MultipartFile.fromPath(
    'file',
    imageFile.path,
    contentType: MediaType('image', 'jpeg'),
  );
  request.files.add(multipartFile);

  try {
    final streamedResponse = await request.send();
    final response = await http.Response.fromStream(streamedResponse);
    print(response.body);
    if (response.statusCode == 201) {
      return true;
    } else {
      debugPrint('Failed to upload image: ${response.statusCode}, ${response.body}');
      return false;
    }
  } catch (e) {
    if (kDebugMode) {
      debugPrint('Error occurred: $e');
    }
    return false;
  }
}