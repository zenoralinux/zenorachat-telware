import 'dart:convert';
import 'dart:typed_data';

/// Identifies the actual sticker payload instead of trusting the original
/// filename or the HTTP Content-Type header. Zenora serves Telegram-style
/// animated video stickers as WebM/VP8 or WebM/VP9 with an alpha channel.
String? detectStickerExtension(Uint8List bytes) {
  if (bytes.length >= 4 &&
      bytes[0] == 0x1a &&
      bytes[1] == 0x45 &&
      bytes[2] == 0xdf &&
      bytes[3] == 0xa3) {
    return 'webm';
  }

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
    final previewEnd =
        (firstNonWhitespace + 4096).clamp(0, bytes.length).toInt();
    final preview = utf8.decode(
      bytes.sublist(firstNonWhitespace, previewEnd),
      allowMalformed: true,
    );
    if (preview.contains('"layers"') && preview.contains('"v"')) {
      return 'json';
    }
  }

  return null;
}

/// Returns a normalized extension for files already stored in the local cache.
String? stickerExtensionFromPath(String? path) {
  final normalized = (path ?? '').trim().toLowerCase();
  if (normalized.isEmpty) return null;

  const extensions = <String>[
    '.webm',
    '.tgs',
    '.json',
    '.webp',
    '.gif',
    '.png',
    '.jpg',
    '.jpeg',
  ];

  for (final extension in extensions) {
    if (normalized.endsWith(extension)) {
      return extension.substring(1);
    }
  }
  return null;
}

 
/// Returns the alpha-preserving sidecar preview for public sticker-pack files.
/// Protected media URLs and unrelated assets deliberately fall back to the
/// local silhouette placeholder instead of guessing an endpoint.
String stickerPreviewUrlFromMediaUrl(String? mediaUrl) {
  final raw = (mediaUrl ?? '').trim();
  if (raw.isEmpty) return '';
  final uri = Uri.tryParse(raw);
  if (uri == null ||
      !uri.hasScheme ||
      !uri.path.contains('/stickers/') ||
      !RegExp(r'\.(webp|webm)$', caseSensitive: false).hasMatch(uri.path)) {
    return '';
  }
  // Preserve query and fragment parameters because some deployments return
  // signed public media URLs. Rebuilding the URI from host/path alone drops
  // those parameters and makes the poster unavailable.
  return uri.replace(path: '${uri.path}.preview.webp').toString();
}
