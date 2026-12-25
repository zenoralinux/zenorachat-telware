// Base class for all message contents
import 'dart:typed_data';

import 'package:hive/hive.dart';

part 'message_content.g.dart'; // Part file for generated code

@HiveType(typeId: 32)
class MessageContent {
  @HiveField(0)
  String? fileName;
  @HiveField(1)
  String? filePath;
  @HiveField(2)
  String? mediaUrl;

  MessageContent({this.fileName, this.filePath, this.mediaUrl});

  Map<String, dynamic> toJson() {
    return {};
  }

  MessageContent copyWith() {
    return MessageContent();
  }

  String getContent() {
    return '';
  }

  String? getMediaURL() {
    return null;
  }
}

// For Text Messages
@HiveType(typeId: 15)
class TextContent extends MessageContent {
  @HiveField(3)
  final String text;

  TextContent(this.text);

  @override
  Map<String, dynamic> toJson() => {'text': text};

  @override
  TextContent copyWith({
    String? text,
  }) {
    return TextContent(
      text ?? this.text,
    );
  }

  @override
  String getContent() {
    return text;
  }

  @override
  String? getMediaURL() {
    return null;
  }
}

// For Audio Messages
@HiveType(typeId: 16)
class AudioContent extends MessageContent {
  @HiveField(3)
  final int? duration;
  @HiveField(4)
  final bool? isMusic;
  @HiveField(5)
  final String? downloadUrl;
  // Additive fields preserve compatibility with previously cached messages.
  @HiveField(6)
  final String? title;
  @HiveField(7)
  final String? artist;
  @HiveField(8)
  final String? album;
  @HiveField(9)
  final String? artworkUrl;
  @HiveField(10)
  final String? mime;
  @HiveField(11)
  final int? sizeBytes;
  @HiveField(12)
  final int? uploadId;
  @HiveField(13)
  final String? storedName;

  // Local artwork is ephemeral while an optimistic upload is in flight.
  // The receiver uses artworkUrl returned by the server.
  final String? artworkPath;

  // Transfer state is ephemeral and deliberately excluded from the Hive schema.
  final double uploadProgress;
  final bool isUploading;
  final bool uploadFailed;
  final String? uploadError;

  AudioContent({
    this.isMusic,
    this.downloadUrl,
    super.mediaUrl,
    this.duration,
    super.filePath,
    super.fileName,
    this.title,
    this.artist,
    this.album,
    this.artworkUrl,
    this.mime,
    this.sizeBytes,
    this.uploadId,
    this.storedName,
    this.artworkPath,
    this.uploadProgress = 0,
    this.isUploading = false,
    this.uploadFailed = false,
    this.uploadError,
  });

  @override
  Map<String, dynamic> toJson() => {
        'audioUrl': super.mediaUrl,
        'duration': duration,
        'filePath': super.filePath,
        'fileName': super.fileName,
        'isMusic': isMusic,
        'downloadUrl': downloadUrl,
        'title': title,
        'artist': artist,
        'album': album,
        'artworkUrl': artworkUrl,
        'artworkPath': artworkPath,
        'mime': mime,
        'sizeBytes': sizeBytes,
        'uploadId': uploadId,
        'storedName': storedName,
        'uploadProgress': uploadProgress,
        'isUploading': isUploading,
        'uploadFailed': uploadFailed,
        'uploadError': uploadError,
      };

  @override
  AudioContent copyWith({
    String? audioUrl,
    int? duration,
    String? filePath,
    String? fileName,
    bool? isMusic,
    String? downloadUrl,
    String? title,
    String? artist,
    String? album,
    String? artworkUrl,
    String? mime,
    int? sizeBytes,
    int? uploadId,
    String? storedName,
    String? artworkPath,
    double? uploadProgress,
    bool? isUploading,
    bool? uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    return AudioContent(
      mediaUrl: audioUrl ?? super.mediaUrl,
      duration: duration ?? this.duration,
      filePath: filePath ?? super.filePath,
      fileName: fileName ?? super.fileName,
      isMusic: isMusic ?? this.isMusic,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      artworkUrl: artworkUrl ?? this.artworkUrl,
      mime: mime ?? this.mime,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      uploadId: uploadId ?? this.uploadId,
      storedName: storedName ?? this.storedName,
      artworkPath: artworkPath ?? this.artworkPath,
      uploadProgress: uploadProgress ?? this.uploadProgress,
      isUploading: isUploading ?? this.isUploading,
      uploadFailed: uploadFailed ?? this.uploadFailed,
      uploadError: clearUploadError ? null : (uploadError ?? this.uploadError),
    );
  }

  @override
  String getContent() {
    final musicTitle = (title ?? '').trim();
    return musicTitle.isNotEmpty ? musicTitle : (fileName ?? '');
  }

  @override
  String? getMediaURL() {
    return mediaUrl;
  }
}

// For Document Messages (PDFs, Docs and other attachments).
@HiveType(typeId: 17)
class DocumentContent extends MessageContent {
  // Server metadata is reconstructed from the message API and is deliberately
  // kept outside the persisted Hive fields for adapter compatibility.
  final String? downloadUrl;
  final String? storedName;
  final String? mime;
  final int? sizeBytes;

  // Transfer state is ephemeral; it must never survive an app restart as an
  // active upload.
  final double uploadProgress;
  final bool isUploading;
  final bool uploadFailed;
  final String? uploadError;

  DocumentContent({
    super.fileName,
    super.mediaUrl,
    super.filePath,
    this.downloadUrl,
    this.storedName,
    this.mime,
    this.sizeBytes,
    this.uploadProgress = 0,
    this.isUploading = false,
    this.uploadFailed = false,
    this.uploadError,
  });

  @override
  Map<String, dynamic> toJson() => {
        'fileName': super.fileName,
        'fileUrl': super.mediaUrl,
        'filePath': super.filePath,
        'downloadUrl': downloadUrl,
        'storedName': storedName,
        'mime': mime,
        'sizeBytes': sizeBytes,
        'uploadProgress': uploadProgress,
        'isUploading': isUploading,
        'uploadFailed': uploadFailed,
        'uploadError': uploadError,
      };

  @override
  DocumentContent copyWith({
    String? fileName,
    String? fileUrl,
    String? filePath,
    String? downloadUrl,
    String? storedName,
    String? mime,
    int? sizeBytes,
    double? uploadProgress,
    bool? isUploading,
    bool? uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    return DocumentContent(
      fileName: fileName ?? super.fileName,
      mediaUrl: fileUrl ?? super.mediaUrl,
      filePath: filePath ?? super.filePath,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      storedName: storedName ?? this.storedName,
      mime: mime ?? this.mime,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      uploadProgress: uploadProgress ?? this.uploadProgress,
      isUploading: isUploading ?? this.isUploading,
      uploadFailed: uploadFailed ?? this.uploadFailed,
      uploadError: clearUploadError ? null : (uploadError ?? this.uploadError),
    );
  }

  @override
  String getContent() => fileName ?? '';

  @override
  String? getMediaURL() => mediaUrl;
}

// For Image Messages
@HiveType(typeId: 18)
class ImageContent extends MessageContent {
  @HiveField(3)
  final String? caption;
  // Additive fields keep existing Hive type IDs and old cached messages readable.
  @HiveField(4)
  final String? thumbnailUrl;
  @HiveField(5)
  final String? downloadUrl;
  @HiveField(6)
  final int? uploadId;
  @HiveField(7)
  final String? mime;
  @HiveField(8)
  final int? sizeBytes;
  @HiveField(9)
  final int? imageWidth;
  @HiveField(10)
  final int? imageHeight;
  // Each album attachment is stored as a primitive map so no extra Hive
  // adapter/type ID is required for media items.
  @HiveField(11)
  final List<Map<String, dynamic>>? mediaItems;

  // Upload state is ephemeral and intentionally excluded from the Hive schema.
  final double uploadProgress;
  final bool isUploading;
  final bool uploadFailed;
  final String? uploadError;
  final int uploadingMediaIndex;

  ImageContent({
    super.mediaUrl,
    super.filePath,
    super.fileName,
    this.caption,
    this.thumbnailUrl,
    this.downloadUrl,
    this.uploadId,
    this.mime,
    this.sizeBytes,
    this.imageWidth,
    this.imageHeight,
    this.mediaItems,
    this.uploadProgress = 0,
    this.isUploading = false,
    this.uploadFailed = false,
    this.uploadError,
    this.uploadingMediaIndex = 0,
  });

  @override
  Map<String, dynamic> toJson() => {
        'imageUrl': super.mediaUrl,
        'filePath': super.filePath,
        'fileName': super.fileName,
        'caption': caption,
        'thumbnailUrl': thumbnailUrl,
        'downloadUrl': downloadUrl,
        'uploadId': uploadId,
        'mime': mime,
        'sizeBytes': sizeBytes,
        'imageWidth': imageWidth,
        'imageHeight': imageHeight,
        'mediaItems': mediaItems,
        'uploadProgress': uploadProgress,
        'isUploading': isUploading,
        'uploadFailed': uploadFailed,
        'uploadError': uploadError,
        'uploadingMediaIndex': uploadingMediaIndex,
      };

  @override
  ImageContent copyWith({
    String? imageUrl,
    Uint8List? imageBytes,
    String? filePath,
    String? fileName,
    String? caption,
    String? thumbnailUrl,
    String? downloadUrl,
    int? uploadId,
    String? mime,
    int? sizeBytes,
    int? imageWidth,
    int? imageHeight,
    List<Map<String, dynamic>>? mediaItems,
    double? uploadProgress,
    bool? isUploading,
    bool? uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
    int? uploadingMediaIndex,
  }) {
    return ImageContent(
      mediaUrl: imageUrl ?? super.mediaUrl,
      filePath: filePath ?? super.filePath,
      fileName: fileName ?? super.fileName,
      caption: caption ?? this.caption,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      uploadId: uploadId ?? this.uploadId,
      mime: mime ?? this.mime,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      imageWidth: imageWidth ?? this.imageWidth,
      imageHeight: imageHeight ?? this.imageHeight,
      mediaItems: mediaItems ?? this.mediaItems,
      uploadProgress: uploadProgress ?? this.uploadProgress,
      isUploading: isUploading ?? this.isUploading,
      uploadFailed: uploadFailed ?? this.uploadFailed,
      uploadError: clearUploadError ? null : (uploadError ?? this.uploadError),
      uploadingMediaIndex: uploadingMediaIndex ?? this.uploadingMediaIndex,
    );
  }

  @override
  String getContent() {
    return caption?.isNotEmpty == true ? (caption ?? '') : (fileName ?? '');
  }

  @override
  String? getMediaURL() {
    return mediaUrl;
  }
}

// For ordinary videos and Telegram-style circular Video Notes.
@HiveType(typeId: 19)
class VideoContent extends MessageContent {
  @HiveField(3)
  final int? duration;
  // Appended Hive fields preserve compatibility with previously cached records.
  @HiveField(4)
  final bool isVideoNote;
  @HiveField(5)
  final String? thumbnailUrl;
  @HiveField(6)
  final String? downloadUrl;
  @HiveField(7)
  final String? caption;
  @HiveField(8)
  final int? uploadId;
  @HiveField(9)
  final String? mime;
  @HiveField(10)
  final int? sizeBytes;
  @HiveField(11)
  final int? videoWidth;
  @HiveField(12)
  final int? videoHeight;
  @HiveField(13)
  final String? storedName;

  // Transfer state is intentionally ephemeral, like AudioContent's fields.
  final double uploadProgress;
  final bool isUploading;
  final bool uploadFailed;
  final String? uploadError;

  VideoContent({
    super.mediaUrl,
    this.duration,
    super.fileName,
    super.filePath,
    this.isVideoNote = false,
    this.thumbnailUrl,
    this.downloadUrl,
    this.caption,
    this.uploadId,
    this.mime,
    this.sizeBytes,
    this.videoWidth,
    this.videoHeight,
    this.storedName,
    this.uploadProgress = 0,
    this.isUploading = false,
    this.uploadFailed = false,
    this.uploadError,
  });

  @override
  Map<String, dynamic> toJson() => {
        'videoUrl': super.mediaUrl,
        'duration': duration,
        'filePath': super.filePath,
        'fileName': super.fileName,
        'isVideoNote': isVideoNote,
        'thumbnailUrl': thumbnailUrl,
        'downloadUrl': downloadUrl,
        'caption': caption,
        'uploadId': uploadId,
        'mime': mime,
        'sizeBytes': sizeBytes,
        'videoWidth': videoWidth,
        'videoHeight': videoHeight,
        'storedName': storedName,
        'uploadProgress': uploadProgress,
        'isUploading': isUploading,
        'uploadFailed': uploadFailed,
        'uploadError': uploadError,
      };

  @override
  VideoContent copyWith({
    String? videoUrl,
    int? duration,
    String? filePath,
    String? fileName,
    bool? isVideoNote,
    String? thumbnailUrl,
    String? downloadUrl,
    String? caption,
    int? uploadId,
    String? mime,
    int? sizeBytes,
    int? videoWidth,
    int? videoHeight,
    String? storedName,
    double? uploadProgress,
    bool? isUploading,
    bool? uploadFailed,
    String? uploadError,
    bool clearUploadError = false,
  }) {
    return VideoContent(
      mediaUrl: videoUrl ?? super.mediaUrl,
      duration: duration ?? this.duration,
      filePath: filePath ?? super.filePath,
      fileName: fileName ?? super.fileName,
      isVideoNote: isVideoNote ?? this.isVideoNote,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      caption: caption ?? this.caption,
      uploadId: uploadId ?? this.uploadId,
      mime: mime ?? this.mime,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      videoWidth: videoWidth ?? this.videoWidth,
      videoHeight: videoHeight ?? this.videoHeight,
      storedName: storedName ?? this.storedName,
      uploadProgress: uploadProgress ?? this.uploadProgress,
      isUploading: isUploading ?? this.isUploading,
      uploadFailed: uploadFailed ?? this.uploadFailed,
      uploadError: clearUploadError ? null : (uploadError ?? this.uploadError),
    );
  }

  @override
  String getContent() => caption?.isNotEmpty == true ? caption! : (fileName ?? '');

  @override
  String? getMediaURL() => mediaUrl;
}

// for emoji, gifs and stickers
@HiveType(typeId: 20)
class EmojiContent extends MessageContent {
  EmojiContent({super.mediaUrl, super.fileName, super.filePath});

  @override
  Map<String, dynamic> toJson() => {
        'emojiUrl': super.mediaUrl,
        'emojiName': super.fileName,
        'filePath': filePath,
      };

  @override
  EmojiContent copyWith({
    String? emojiUrl,
    String? emojiName,
    String? filePath,
  }) {
    return EmojiContent(
      mediaUrl: emojiUrl ?? super.mediaUrl,
      fileName: emojiName ?? super.fileName,
      filePath: filePath ?? super.filePath,
    );
  }

  @override
  String getContent() {
    return fileName ?? '';
  }

  @override
  String? getMediaURL() {
    return mediaUrl;
  }
}

@HiveType(typeId: 21)
class GIFContent extends MessageContent {
  @HiveField(3)
  final int? uploadId;
  @HiveField(4)
  final String? mime;
  @HiveField(5)
  final int? gifWidth;
  @HiveField(6)
  final int? gifHeight;
  // Appended Hive fields preserve the adapter contract for existing messages.
  @HiveField(7)
  final String? downloadUrl;
  @HiveField(8)
  final String? storedName;
  @HiveField(9)
  final int? sizeBytes;
  @HiveField(10)
  final String? thumbnailUrl;
  @HiveField(11)
  final int? duration;

  GIFContent({
    super.mediaUrl,
    super.fileName,
    super.filePath,
    this.uploadId,
    this.mime,
    this.gifWidth,
    this.gifHeight,
    this.downloadUrl,
    this.storedName,
    this.sizeBytes,
    this.thumbnailUrl,
    this.duration,
  });

  @override
  Map<String, dynamic> toJson() => {
        'gifUrl': super.mediaUrl,
        'gifName': super.fileName,
        'filePath': super.filePath,
        'uploadId': uploadId,
        'mime': mime,
        'gifWidth': gifWidth,
        'gifHeight': gifHeight,
        'downloadUrl': downloadUrl,
        'storedName': storedName,
        'sizeBytes': sizeBytes,
        'thumbnailUrl': thumbnailUrl,
        'duration': duration,
      };

  @override
  GIFContent copyWith({
    String? gifUrl,
    String? gifName,
    String? filePath,
    int? uploadId,
    String? mime,
    int? gifWidth,
    int? gifHeight,
    String? downloadUrl,
    String? storedName,
    int? sizeBytes,
    String? thumbnailUrl,
    int? duration,
  }) {
    return GIFContent(
      mediaUrl: gifUrl ?? super.mediaUrl,
      fileName: gifName ?? super.fileName,
      filePath: filePath ?? super.filePath,
      uploadId: uploadId ?? this.uploadId,
      mime: mime ?? this.mime,
      gifWidth: gifWidth ?? this.gifWidth,
      gifHeight: gifHeight ?? this.gifHeight,
      downloadUrl: downloadUrl ?? this.downloadUrl,
      storedName: storedName ?? this.storedName,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
      duration: duration ?? this.duration,
    );
  }

  @override
  String getContent() => fileName ?? '';

  @override
  String? getMediaURL() => mediaUrl;
}

@HiveType(typeId: 22)
class StickerContent extends MessageContent {
  /// Ephemeral API metadata; older Hive records remain readable without it.
  final String? previewUrl;

  StickerContent({
    super.mediaUrl,
    super.fileName,
    super.filePath,
    this.previewUrl,
  });

  @override
  Map<String, dynamic> toJson() => {
        'stickerUrl': super.mediaUrl,
        'stickerName': super.fileName,
        'filePath': super.filePath,
        'stickerPreviewUrl': previewUrl,
      };

  @override
  StickerContent copyWith({
    String? stickerUrl,
    String? stickerName,
    String? filePath,
    String? previewUrl,
  }) {
    return StickerContent(
      mediaUrl: stickerUrl ?? super.mediaUrl,
      fileName: stickerName ?? super.fileName,
      filePath: filePath ?? super.filePath,
      previewUrl: previewUrl ?? this.previewUrl,
    );
  }

  @override
  String getContent() {
    return fileName ?? '';
  }

  @override
  String? getMediaURL() {
    return mediaUrl;
  }
}
