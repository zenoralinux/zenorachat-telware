/// Returns the first non-empty media URL without letting blank fields
/// shadow older API thumbnail fields.
String zenoraFirstNonEmptyMediaUrl(Iterable<dynamic> candidates) {
  final seen = <String>{};
  for (final candidate in candidates) {
    final url = (candidate ?? '').toString().trim();
    if (url.isEmpty || !seen.add(url)) continue;
    return url;
  }
  return '';
}
