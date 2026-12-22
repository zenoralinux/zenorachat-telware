/// Resolve the user-visible filename sent with a Zenora chunk upload.
///
/// File pickers may copy a source into a generated temporary path. Prefer the
/// original display name, keep Unicode intact, and pass only the final path
/// segment to the API.
String normalizeZenoraUploadFileName(
  String? preferredName,
  String fallbackName,
) {
  String clean(String value) {
    final pathLike = value.trim().replaceAll('\\\\', '/');
    final leaf = pathLike.split('/').last.trim();
    if (leaf.isEmpty || leaf == '.' || leaf == '..') return '';
    return leaf.replaceAll(RegExp(r'[\\x00-\\x1F\\x7F]'), '_').trim();
  }

  final preferred = clean(preferredName ?? '');
  if (preferred.isNotEmpty) return preferred;

  final fallback = clean(fallbackName);
  return fallback.isNotEmpty ? fallback : 'attachment.bin';
}
