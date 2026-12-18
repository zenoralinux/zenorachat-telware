class GifItem {
  final int uploadId;
  final String tenorId;
  final String title;
  final String url;
  final String previewUrl;
  final String name;
  final String mime;
  final int width;
  final int height;
  final int sizeBytes;

  const GifItem({
    this.uploadId = 0,
    this.tenorId = '',
    this.title = '',
    required this.url,
    this.previewUrl = '',
    this.name = 'GIF',
    this.mime = '',
    this.width = 0,
    this.height = 0,
    this.sizeBytes = 0,
  });

  factory GifItem.fromSavedMap(Map<String, dynamic> map) {
    final url = (map['url'] ?? map['file_url'] ?? '').toString().trim();
    final mime = (map['mime'] ?? map['mime_type'] ?? '').toString().trim().toLowerCase();
    final name = (map['name'] ?? map['original_name'] ?? 'GIF').toString().trim();
    return GifItem(
      uploadId: _gifInt(map['upload_id'] ?? map['id']),
      url: url,
      previewUrl: (map['thumbnail_url'] ?? map['preview_url'] ?? url).toString().trim(),
      name: name.isEmpty ? 'GIF' : name,
      mime: mime,
      width: _gifInt(map['width']),
      height: _gifInt(map['height']),
      sizeBytes: _gifInt(map['size_bytes']),
    );
  }

  factory GifItem.fromSearchMap(Map<String, dynamic> map) {
    final url = (map['gif_url'] ?? map['url'] ?? '').toString().trim();
    final preview = (map['preview_url'] ?? map['gif_url'] ?? url).toString().trim();
    final id = (map['id'] ?? map['tenor_id'] ?? '').toString().trim();
    final title = (map['title'] ?? map['content_description'] ?? 'GIF').toString().trim();
    return GifItem(
      tenorId: id,
      title: title,
      url: url,
      previewUrl: preview,
      name: title.isEmpty ? 'GIF' : title,
      mime: (map['mime'] ?? 'image/gif').toString().trim().toLowerCase(),
      width: _gifInt(map['width']),
      height: _gifInt(map['height']),
    );
  }

  factory GifItem.fromImportedMap(Map<String, dynamic> map) {
    return GifItem(
      uploadId: _gifInt(map['upload_id']),
      tenorId: (map['tenor_id'] ?? '').toString().trim(),
      title: (map['name'] ?? 'GIF').toString().trim(),
      url: (map['url'] ?? '').toString().trim(),
      previewUrl: (map['thumbnail_url'] ?? map['url'] ?? '').toString().trim(),
      name: (map['name'] ?? 'GIF').toString().trim(),
      mime: (map['mime'] ?? 'video/mp4').toString().trim().toLowerCase(),
      width: _gifInt(map['width']),
      height: _gifInt(map['height']),
      sizeBytes: _gifInt(map['size_bytes']),
    );
  }

  GifItem copyWith({String? url, String? previewUrl}) => GifItem(
        uploadId: uploadId,
        tenorId: tenorId,
        title: title,
        url: url ?? this.url,
        previewUrl: previewUrl ?? this.previewUrl,
        name: name,
        mime: mime,
        width: width,
        height: height,
        sizeBytes: sizeBytes,
      );

  bool get isVideo {
    final normalizedMime = mime.toLowerCase();
    final normalizedName = name.toLowerCase();
    final normalizedUrl = url.toLowerCase().split('?').first;
    return normalizedMime.startsWith('video/') ||
        normalizedName.endsWith('.mp4') ||
        normalizedUrl.endsWith('.mp4');
  }
}

class GifSearchPage {
  final List<GifItem> gifs;
  final String next;

  const GifSearchPage({required this.gifs, required this.next});
}

int _gifInt(dynamic value) {
  if (value is num) return value.toInt();
  return int.tryParse((value ?? '').toString().trim()) ?? 0;
}
