import 'dart:io';
import 'dart:typed_data';
import 'dart:math';
import 'package:faker/faker.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import '../../../core/constants/server_constants.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/services/zenora_api_client.dart';

bool _isZenoraProtectedUrl(Uri uri) {
  final client = ZenoraApiClient.instance;
  final apiOrigin = Uri.parse(client.apiBaseUrl).origin;
  final webOrigin = Uri.parse(client.webBaseUrl).origin;
  return uri.hasScheme && uri.origin == apiOrigin && uri.origin == webOrigin;
}

Future<Uint8List?> _downloadMediaBytes(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;

  if (_isZenoraProtectedUrl(uri)) {
    // Zenora media endpoints can require the PHP session cookie. Never send
    // that cookie to an arbitrary host; the client validates the exact origin.
    return ZenoraApiClient.instance.downloadProtectedBytes(url);
  }

  final response = await http.get(uri);
  if (response.statusCode != 200) {
    debugPrint('Failed to download file. Status code: ${response.statusCode}');
    return null;
  }
  return response.bodyBytes;
}

Future<String?> downloadAndSaveFile(
    String? url, String? originalFileName) async {
  if (url == null || url.isEmpty) return null;

  // Resolve API-relative media paths while retaining the legacy public URL
  // fallback for Telware demo assets.
  if (!url.startsWith('http')) {
    final resolvedUrl = ZenoraApiClient.instance.resolvePublicUrl(url);
    if (resolvedUrl.isEmpty) return null;
    url = resolvedUrl;
  }

  try {
    final fileBytes = await _downloadMediaBytes(url);
    if (fileBytes == null || fileBytes.isEmpty) return null;

    final Directory directory = await getTemporaryDirectory();
    final parsed = Uri.parse(url);
    final rawName = originalFileName?.trim().isNotEmpty == true
        ? originalFileName!.trim()
        : parsed.pathSegments.isNotEmpty
            ? parsed.pathSegments.last
            : 'zenora-media';
    final safeName = rawName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final filePath = '${directory.path}/$safeName';
    await File(filePath).writeAsBytes(fileBytes, flush: true);

    debugPrint('File saved at: $filePath');
    return filePath;
  } catch (e) {
    debugPrint('Error downloading file: $e');
    return null;
  }
}


// Sticker payloads can be Telegram TGS (gzip-compressed Lottie), raw Lottie
// JSON, or image formats. Keep a durable cache and never treat an HTTP error
// page or an unsupported payload as a successfully downloaded sticker.
final Map<String, Future<String?>> _stickerDownloadsInFlight =
    <String, Future<String?>>{};

String? _detectStickerExtension(Uint8List bytes) {
  if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
    return 'tgs';
  }

  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0d &&
      bytes[5] == 0x0a &&
      bytes[6] == 0x1a &&
      bytes[7] == 0x0a) {
    return 'png';
  }

  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'webp';
  }

  if (bytes.length >= 6) {
    final signature = String.fromCharCodes(bytes.sublist(0, 6));
    if (signature == 'GIF87a' || signature == 'GIF89a') return 'gif';
  }

  if (bytes.length >= 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff) {
    return 'jpg';
  }

  var firstNonWhitespace = 0;
  while (firstNonWhitespace < bytes.length &&
      (bytes[firstNonWhitespace] == 0x20 ||
          bytes[firstNonWhitespace] == 0x09 ||
          bytes[firstNonWhitespace] == 0x0a ||
          bytes[firstNonWhitespace] == 0x0d)) {
    firstNonWhitespace++;
  }
  if (firstNonWhitespace < bytes.length && bytes[firstNonWhitespace] == 0x7b) {
    final previewEnd = (firstNonWhitespace + 4096).clamp(0, bytes.length).toInt();
    final preview =
        String.fromCharCodes(bytes.sublist(firstNonWhitespace, previewEnd));
    if (preview.contains('"layers"') && preview.contains('"v"')) {
      return 'json';
    }
  }

  return null;
}

int _stableStickerHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

Future<String?> _downloadAndCacheSticker(String url, String? originalFileName) async {
  try {
    final bytes = await _downloadMediaBytes(url)
        .timeout(const Duration(seconds: 45));
    if (bytes == null || bytes.isEmpty) return null;

    final extension = _detectStickerExtension(bytes);
    if (extension == null) {
      debugPrint('Unsupported or invalid sticker payload from $url');
      return null;
    }

    final directory = Directory(
      '${(await getApplicationSupportDirectory()).path}/zenora-stickers',
    );
    await directory.create(recursive: true);

    final cacheIdentity = '$url|${originalFileName?.trim() ?? ''}';
    final cacheName =
        'sticker_${_stableStickerHash(cacheIdentity).toRadixString(16)}.$extension';
    final destination = File('${directory.path}/$cacheName');

    if (await destination.exists()) {
      final existingBytes = await destination.readAsBytes();
      if (_detectStickerExtension(existingBytes) == extension) {
        return destination.path;
      }
    }

    final temporary = File(
      '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    await temporary.writeAsBytes(bytes, flush: true);

    final writtenBytes = await temporary.readAsBytes();
    if (_detectStickerExtension(writtenBytes) != extension) {
      await temporary.delete();
      return null;
    }

    if (await destination.exists()) {
      await destination.delete();
    }
    final savedFile = await temporary.rename(destination.path);
    return savedFile.path;
  } catch (error) {
    debugPrint('Sticker download/cache failed: $error');
    return null;
  }
}

/// Downloads a sticker once per URL and stores it in application support
/// storage so the cached file survives chat navigation and app restarts.
Future<String?> downloadAndSaveStickerFile(
  String? url,
  String? originalFileName,
) async {
  if (url == null || url.trim().isEmpty) return null;

  var resolvedUrl = url.trim();
  if (!resolvedUrl.startsWith('http')) {
    resolvedUrl = ZenoraApiClient.instance.resolvePublicUrl(resolvedUrl);
    if (resolvedUrl.isEmpty) return null;
  }

  final existingTask = _stickerDownloadsInFlight[resolvedUrl];
  if (existingTask != null) return existingTask;

  final task = _downloadAndCacheSticker(resolvedUrl, originalFileName);
  _stickerDownloadsInFlight[resolvedUrl] = task;
  try {
    return await task;
  } finally {
    if (identical(_stickerDownloadsInFlight[resolvedUrl], task)) {
      _stickerDownloadsInFlight.remove(resolvedUrl);
    }
  }
}


Future<void> downloadFile(String url, String fileName) async {
  final status = await Permission.storage.request();
  if (!status.isGranted) {
    debugPrint('Permission denied');
    return;
  }

  try {
    final Directory? directory = await getExternalStorageDirectory();
    if (directory == null) {
      debugPrint('Download directory is unavailable.');
      return;
    }
    final filePath = '${directory.path}/$fileName';
    final uri = Uri.tryParse(url);
    if (uri != null && uri.hasScheme && _isZenoraProtectedUrl(uri)) {
      final bytes = await ZenoraApiClient.instance.downloadProtectedBytes(url);
      if (bytes == null || bytes.isEmpty) {
        debugPrint('Authenticated Zenora media download failed.');
        return;
      }
      await File(filePath).writeAsBytes(bytes, flush: true);
    } else {
      final dio = Dio();
      await dio.download(
        url,
        filePath,
        onReceiveProgress: (received, total) {
          if (total > 0) {
            debugPrint('${(received / total * 100).toStringAsFixed(0)}%');
          }
        },
      );
    }
    debugPrint('File downloaded to: $filePath');
  } catch (e) {
    debugPrint('Download error: $e');
  }
}

bool doesFileExistSync(String filePath) {
  final file = File(filePath);
  return file.existsSync();
}

/////////////////////////////////////
// update file path
//TODO MUST BE UPDATED WHEN ADDING OTHER CHAT TYPES

List<ChatModel> updateMessagesFilePath(List<ChatModel> chats,
    {String? filePath}) {
  // Iterate through each chat and update messages if the file path is invalid
  return chats.map((chat) {
    List<MessageModel> updatedMessages = chat.messages.map((message) {
      return updateMessageIfFileMissing(message, filePath);
    }).toList();

    return chat.copyWith(messages: updatedMessages);
  }).toList();
}

MessageModel updateMessageIfFileMissing(
    MessageModel message, String? filePath) {
  final content = message.content;

  // Check if the file exists
  bool fileExists(String? path) => path != null && doesFileExistSync(path);

  switch (message.messageContentType) {
    case MessageContentType.image:
      return updateContent<ImageContent>(
          message, content as ImageContent, fileExists, filePath);

    case MessageContentType.video:
      return updateContent<VideoContent>(
          message, content as VideoContent, fileExists, filePath);

    case MessageContentType.audio:
      return updateContent<AudioContent>(
          message, content as AudioContent, fileExists, filePath);

    case MessageContentType.file:
      return updateContent<DocumentContent>(
          message, content as DocumentContent, fileExists, filePath);

    case MessageContentType.sticker:
      return updateContent<StickerContent>(
          message, content as StickerContent, fileExists, filePath);

    case MessageContentType.GIF:
      return updateContent<GIFContent>(
          message, content as GIFContent, fileExists, filePath);

    case MessageContentType.emoji:
      return updateContent<EmojiContent>(
          message, content as EmojiContent, fileExists, filePath);

    default:
      return message;
  }
}

// Generic function to handle content updates based on file existence
MessageModel updateContent<T>(MessageModel message, T content,
    bool Function(String?) fileExists, String? newFilePath) {
  final filePath = (content as dynamic).filePath;
  if (!fileExists(filePath)) {
    return message.copyWith(content: content.copyWith(filePath: newFilePath));
  }
  return message;
}

/////////////////////////////////////

// TODO: ADD OTHER CHAT TYPES
MessageContent createMessageContent({
  required MessageContentType contentType,
  String? filePath,
  String? fileName,
  String? mediaUrl,
  int? duration,
  String text = '',
  bool isMusic = false,
}) {
  switch (contentType) {
    case MessageContentType.text || MessageContentType.link:
      return TextContent(text);
    case MessageContentType.image:
      return ImageContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
        caption: text,
      );
    case MessageContentType.video:
      return VideoContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
        duration: duration,
      );
    case MessageContentType.audio:
      return AudioContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
        duration: duration,
        isMusic: isMusic,
      );
    case MessageContentType.file:
      return DocumentContent(
        mediaUrl: mediaUrl,
        filePath: filePath,
        fileName: fileName ??
            (filePath != null ? filePath.split('/').last : "Untitled"),
      );
    case MessageContentType.sticker:
      return StickerContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
      );
    case MessageContentType.GIF:
      return GIFContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
      );
    case MessageContentType.emoji:
      return EmojiContent(
        filePath: filePath,
        fileName: fileName,
        mediaUrl: mediaUrl,
      );
    default:
      return TextContent('This is a text message for unknown content type');
  }
}

String getUniqueMessageId() {
  return faker.guid.guid();
}

String getRandomLottieAnimation() {
  // List of Lottie animation paths
  List<String> lottieAnimations = [
    'assets/tgs/curious_pigeon.tgs',
    'assets/tgs/fruity_king.tgs',
    'assets/tgs/graceful_elmo.tgs',
    'assets/tgs/hello_anteater.tgs',
    'assets/tgs/hello_astronaut.tgs',
    'assets/tgs/hello_badger.tgs',
    'assets/tgs/hello_bee.tgs',
    'assets/tgs/hello_cat.tgs',
    'assets/tgs/hello_clouds.tgs',
    'assets/tgs/hello_duck.tgs',
    'assets/tgs/hello_elmo.tgs',
    'assets/tgs/hello_fish.tgs',
    'assets/tgs/hello_flower.tgs',
    'assets/tgs/hello_food.tgs',
    'assets/tgs/hello_fridge.tgs',
    'assets/tgs/hello_ghoul.tgs',
    'assets/tgs/hello_king.tgs',
    'assets/tgs/hello_lama.tgs',
    'assets/tgs/hello_monkey.tgs',
    'assets/tgs/hello_pigeon.tgs',
    'assets/tgs/hello_possum.tgs',
    'assets/tgs/hello_rat.tgs',
    'assets/tgs/hello_seal.tgs',
    'assets/tgs/hello_shawn_sheep.tgs',
    'assets/tgs/hello_snail_rabbit.tgs',
    'assets/tgs/hello_virus.tgs',
    'assets/tgs/hello_water_animal.tgs',
    'assets/tgs/hello_whales.tgs',
    'assets/tgs/muscles_wizard.tgs',
    'assets/tgs/plague_doctor.tgs',
    'assets/tgs/screaming_elmo.tgs',
    'assets/tgs/shy_elmo.tgs',
    'assets/tgs/sick_wizard.tgs',
    'assets/tgs/snowman.tgs',
    'assets/tgs/spinny_jelly.tgs',
    'assets/tgs/sus_moon.tgs',
    'assets/tgs/toiletpaper.tgs',
  ];

  // Generate a random index
  Random random = Random();
  int randomIndex =
      random.nextInt(lottieAnimations.length); // Gets a random index

  // Return the randomly chosen Lottie animation path
  return lottieAnimations[randomIndex];
}
