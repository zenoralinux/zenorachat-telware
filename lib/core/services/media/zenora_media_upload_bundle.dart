import 'dart:io';

/// A cached, locally-created upload plus its lightweight display derivatives.
///
/// The source media remains separate from the derivative files. For ordinary
/// still photos [uploadFile] may be a size-reduced copy; for GIFs and videos it
/// always points to the untouched source file.
class ZenoraMediaUploadBundle {
  const ZenoraMediaUploadBundle({
    required this.uploadFile,
    required this.originalFileName,
    required this.mediaKind,
    required this.sourceWidth,
    required this.sourceHeight,
    required this.derivativeFiles,
    required this.manifest,
  });

  final File uploadFile;
  final String originalFileName;
  final String mediaKind;
  final int sourceWidth;
  final int sourceHeight;
  final Map<String, File> derivativeFiles;
  final Map<String, dynamic> manifest;

  int get derivativeBytes => derivativeFiles.values.fold<int>(
        0,
        (total, file) => total + (file.existsSync() ? file.lengthSync() : 0),
      );
}
