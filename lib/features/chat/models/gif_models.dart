class GifItem {
  final int uploadId;
  final String tenorId;
  final String title;
  final String url;
  final String previewUrl;
  final String downloadUrl;
  final String storedName;
  final String filePath;
  final String name;
  final String mime;
  final int width;
  final int height;
  final int sizeBytes;
  final int duration;

  const GifItem({
    this.uploadId = 0,
    this.tenorId = '',
    this.title = '',
    required this.url,
    this.previewUrl = '',
    this.downloadUrl = '',
    this.storedName = '',
    this.filePath = '',
    this.name = 'GIF',
    this.mime = '',
    this.width = 0,
    this.height = 0,
    this.sizeBytes = 0,
    this.duration = 0,
  });

  factory GifItem.fromSavedMap(Map<String, dynamic> map) {
    final url = (map['url'] ?? map['file_url'] ?? '').toString().trim();
    final mime = (map['mime'] ?? map['mime_type'] ?? '')
        .toString().trim().toLowerCase();
    final name = (map['name'] ?? map['original_name'] ?? 'GIF').toString().trim();
    return GifItem(
      uploadId: _gifInt(map['upload_id'] ?? map['id']),
      url: url,
      previewUrl: (map['thumbnail_url'] ?? map['preview_url'] ?? url).toString().trim(),
      downloadUrl: (map['download_url'] ?? '').toString().trim(),
      storedName: (map['stored_name'] ?? '').toString().trim(),
      filePath: (map['file_path'] ?? map['filePath'] ?? '').toString().trim(),
      name: name.isEmpty ? 'GIF' : name,
      mime: mime,
      width: _gifInt(map['width'] ?? map['media_width']),
      height: _gifInt(map['height'] ?? map['media_height']),
      sizeBytes: _gifInt(map['size_bytes']),
      duration: _gifInt(map['duration'] ?? map['media_duration']),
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
      duration: _gifInt(map['duration']),
    );
  }

  factory GifItem.fromImportedMap(Map<String, dynamic> map) {
    return GifItem(
      uploadId: _gifInt(map['upload_id']),
      tenorId: (map['tenor_id'] ?? '').toString().trim(),
      title: (map['name'] ?? 'GIF').toString().trim(),
      url: (map['url'] ?? '').toString().trim(),
      previewUrl: (map['thumbnail_url'] ?? map['preview_url'] ?? map['url'] ?? '')
          .toString().trim(),
      downloadUrl: (map['download_url'] ?? '').toString().trim(),
      storedName: (map['stored_name'] ?? '').toString().trim(),
      name: (map['name'] ?? 'GIF').toString().trim(),
      mime: (map['mime'] ?? 'video/mp4').toString().trim().toLowerCase(),
      width: _gifInt(map['width']),
      height: _gifInt(map['height']),
      sizeBytes: _gifInt(map['size_bytes']),
      duration: _gifInt(map['duration']),
    );
  }

  GifItem copyWith({
    String? url,
    String? previewUrl,
    String? downloadUrl,
    String? storedName,
    String? filePath,
    String? name,
    String? mime,
    int? width,
    int? height,
    int? sizeBytes,
    int? duration,
  }) =>
      GifItem(
        uploadId: uploadId,
        tenorId: tenorId,
        title: title,
        url: url ?? this.url,
        previewUrl: previewUrl ?? this.previewUrl,
        downloadUrl: downloadUrl ?? this.downloadUrl,
        storedName: storedName ?? this.storedName,
        filePath: filePath ?? this.filePath,
        name: name ?? this.name,
        mime: mime ?? this.mime,
        width: width ?? this.width,
        height: height ?? this.height,
        sizeBytes: sizeBytes ?? this.sizeBytes,
        duration: duration ?? this.duration,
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
