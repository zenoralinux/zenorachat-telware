import 'dart:io';
import 'dart:math';
import 'package:faker/faker.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:telware_cross_platform/core/models/chat_model.dart';
import 'package:telware_cross_platform/core/models/message_model.dart';
import 'package:telware_cross_platform/features/chat/classes/message_content.dart';
import 'package:telware_cross_platform/features/chat/enum/message_enums.dart';
import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/services/zenora_api_client.dart';
import 'sticker_media_utils.dart';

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


// Video Notes use a durable application-support cache and a disk-streamed
// authenticated download. This avoids holding large recordings in RAM.
final Map<String, Future<String?>> _videoNoteDownloadsInFlight =
    <String, Future<String?>>{};

int _videoNoteCacheHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

Future<String?> cachedVideoNotePath({
  required String url,
  required String? originalFileName,
}) async {
  final normalizedUrl = url.trim();
  if (normalizedUrl.isEmpty || Uri.tryParse(normalizedUrl)?.hasScheme != true) {
    return null;
  }
  final supportDirectory = await getApplicationSupportDirectory();
  final cacheDirectory = Directory('${supportDirectory.path}/zenora-video-notes');
  final original = (originalFileName ?? '').trim();
  final rawExtension = original.contains('.')
      ? original.substring(original.lastIndexOf('.')).toLowerCase()
      : '';
  const supportedExtensions = <String>{
    '.mp4', '.webm', '.mov', '.mkv', '.ogv', '.3gp', '.m4v',
  };
  final extension = supportedExtensions.contains(rawExtension) ? rawExtension : '.mp4';
  final cacheKey = _videoNoteCacheHash('$normalizedUrl|$original').toRadixString(16);
  final cached = File('${cacheDirectory.path}/video_note_$cacheKey$extension');
  if (!await cached.exists() || await cached.length() <= 0) return null;
  return cached.path;
}

Future<String?> downloadAndCacheVideoNote({
  required String url,
  required String? originalFileName,
  required CancelToken cancelToken,
  required void Function(int received, int total) onReceiveProgress,
}) async {
  final normalizedUrl = url.trim();
  if (normalizedUrl.isEmpty) return null;
  final existingTask = _videoNoteDownloadsInFlight[normalizedUrl];
  if (existingTask != null) return existingTask;

  final task = _downloadAndCacheVideoNoteFile(
    normalizedUrl, originalFileName, cancelToken, onReceiveProgress,
  );
  _videoNoteDownloadsInFlight[normalizedUrl] = task;
  try {
    return await task;
  } finally {
    if (identical(_videoNoteDownloadsInFlight[normalizedUrl], task)) {
      _videoNoteDownloadsInFlight.remove(normalizedUrl);
    }
  }
}

Future<String?> _downloadAndCacheVideoNoteFile(
  String url,
  String? originalFileName,
  CancelToken cancelToken,
  void Function(int received, int total) onReceiveProgress,
) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return null;

  final supportDirectory = await getApplicationSupportDirectory();
  final cacheDirectory = Directory('${supportDirectory.path}/zenora-video-notes');
  await cacheDirectory.create(recursive: true);

  final original = (originalFileName ?? '').trim();
  final rawExtension = original.contains('.')
      ? original.substring(original.lastIndexOf('.')).toLowerCase()
      : '';
  const supportedExtensions = <String>{
    '.mp4', '.webm', '.mov', '.mkv', '.ogv', '.3gp', '.m4v',
  };
  final extension =
      supportedExtensions.contains(rawExtension) ? rawExtension : '.mp4';
  final cacheKey = _videoNoteCacheHash('$url|$original').toRadixString(16);
  final destination = File(
    '${cacheDirectory.path}/video_note_$cacheKey$extension',
  );
  if (await destination.exists() && await destination.length() > 0) {
    return destination.path;
  }

  final temporary = File(
    '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.part',
  );
  try {
    final response = await ZenoraApiClient.instance.downloadProtectedFile(
      url: url,
      savePath: temporary.path,
      cancelToken: cancelToken,
      onReceiveProgress: onReceiveProgress,
    );
    final contentType = (response.headers.value('content-type') ?? '')
        .split(';').first.trim().toLowerCase();
    if (contentType.isNotEmpty &&
        !contentType.startsWith('video/') &&
        contentType != 'application/octet-stream') {
      throw const ZenoraApiException(
        'The downloaded asset is not a video message.',
        415,
      );
    }
    if (!await temporary.exists() || await temporary.length() <= 0) {
      throw const ZenoraApiException('The video message download is empty.', 502);
    }
    if (await destination.exists()) await destination.delete();
    final saved = await temporary.rename(destination.path);
    return saved.path;
  } catch (_) {
    if (await temporary.exists()) {
      try { await temporary.delete(); } catch (_) {}
    }
    rethrow;
  }
}

// Sticker payloads can be Telegram TGS (gzip-compressed Lottie), raw Lottie
// JSON, or image formats. Keep a durable cache and never treat an HTTP error
// page or an unsupported payload as a successfully downloaded sticker.
final Map<String, Future<String?>> _stickerDownloadsInFlight =
    <String, Future<String?>>{};

int _stableStickerHash(String value) {
  var hash = 0x811c9dc5;
  for (final unit in value.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

/// Stable filename component used by both the durable cache and its tests.
String stickerCacheFileNameFor(String url, String? originalFileName) {
  final cacheIdentity = '${url.trim()}|${originalFileName?.trim() ?? ''}';
  final cacheHash = _stableStickerHash(cacheIdentity).toRadixString(16);
  return 'sticker_$cacheHash';
}

const List<String> _stickerCacheExtensions = <String>[
  'webm', 'tgs', 'png', 'webp', 'gif', 'jpg', 'json',
];

Future<String> _stickerCacheDirectoryPath() async =>
    '${(await getApplicationSupportDirectory()).path}/zenora-stickers';

Future<bool> _hasValidStickerSignature(File file, String expectedExtension) async {
  try {
    if (!await file.exists() || await file.length() <= 0) return false;
    final handle = await file.open(mode: FileMode.read);
    try {
      // The supported signatures and JSON discriminator are all within the
      // first 4 KiB. Avoid reading multi-megabyte WebM files just to validate
      // a cache hit.
      final header = await handle.read(4096);
      return detectStickerExtension(header) == expectedExtension;
    } finally {
      await handle.close();
    }
  } catch (_) {
    return false;
  }
}

/// Finds a previously downloaded sticker without making any network request.
/// It intentionally uses the same URL + stable-name hash as the writer so a
/// recycled widget or a fresh app process can recover a cache hit offline.
Future<String?> findCachedStickerFile(
  String? url,
  String? originalFileName,
) async {
  if (url == null || url.trim().isEmpty) return null;
  var resolvedUrl = url.trim();
  if (!resolvedUrl.startsWith('http')) {
    resolvedUrl = ZenoraApiClient.instance.resolvePublicUrl(resolvedUrl);
    if (resolvedUrl.isEmpty) return null;
  }

  final cacheBaseName = stickerCacheFileNameFor(resolvedUrl, originalFileName);
  final directory = Directory(await _stickerCacheDirectoryPath());

  for (final extension in _stickerCacheExtensions) {
    final cached = File('${directory.path}/$cacheBaseName.$extension');
    if (!await cached.exists()) continue;
    if (await _hasValidStickerSignature(cached, extension)) {
      return cached.path;
    }
    try {
      await cached.delete();
    } catch (_) {}
  }
  return null;
}

Future<String?> _downloadAndCacheSticker(String url, String? originalFileName) async {
  final existing = await findCachedStickerFile(url, originalFileName);
  if (existing != null) return existing;

  final cacheBaseName = stickerCacheFileNameFor(url, originalFileName);

  try {
    final directory = Directory(await _stickerCacheDirectoryPath());
    await directory.create(recursive: true);

    final bytes = await _downloadMediaBytes(url)
        .timeout(const Duration(seconds: 45));
    if (bytes == null || bytes.isEmpty) return null;

    final extension = detectStickerExtension(bytes);
    if (extension == null) {
      debugPrint('Unsupported or invalid sticker payload from $url');
      return null;
    }

    final destination = File('${directory.path}/$cacheBaseName.$extension');
    if (await _hasValidStickerSignature(destination, extension)) {
      return destination.path;
    }

    final temporary = File(
      '${destination.path}.${DateTime.now().microsecondsSinceEpoch}.part',
    );
    try {
      await temporary.writeAsBytes(bytes, flush: true);
      final writtenBytes = await temporary.readAsBytes();
      if (detectStickerExtension(writtenBytes) != extension) {
        throw const FormatException('Sticker cache validation failed');
      }
      if (await destination.exists()) await destination.delete();
      final savedFile = await temporary.rename(destination.path);
      return savedFile.path;
    } catch (_) {
      if (await temporary.exists()) {
        try {
          await temporary.delete();
        } catch (_) {}
      }
      rethrow;
    }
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

  final requestKey = '$resolvedUrl|${originalFileName?.trim() ?? ''}';
  final cached = await findCachedStickerFile(resolvedUrl, originalFileName);
  if (cached != null) return cached;

  final existingTask = _stickerDownloadsInFlight[requestKey];
  if (existingTask != null) return existingTask;

  final task = _downloadAndCacheSticker(resolvedUrl, originalFileName);
  _stickerDownloadsInFlight[requestKey] = task;
  try {
    return await task;
  } finally {
    if (identical(_stickerDownloadsInFlight[requestKey], task)) {
      _stickerDownloadsInFlight.remove(requestKey);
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
