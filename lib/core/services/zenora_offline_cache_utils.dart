import 'dart:io';
String zenoraOfflineCacheDigest(String value) {
  var first = 0x811c9dc5, second = 0x45d9f3b;
  for (final unit in value.codeUnits) {
    first ^= unit; first = (first * 0x01000193) & 0xFFFFFFFF;
    second ^= unit + 0x9e3779b9; second = (second * 0x27d4eb2d) & 0xFFFFFFFF;
  }
  return first.toRadixString(16).padLeft(8, '0') + second.toRadixString(16).padLeft(8, '0');
}
String zenoraOfflineSearchCacheKey({required String namespace, required String identity}) {
  final safeNamespace = namespace.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
  return '$safeNamespace-${zenoraOfflineCacheDigest(identity)}';
}
String zenoraScopedTransferKey({required String accountScope, required String cacheKey, required String url}) =>
    '${accountScope.trim()}|${cacheKey.trim()}|${zenoraOfflineCacheDigest(url.trim())}';
String zenoraProtectedMediaCacheKey({required String cacheKey, required String url}) {
  final safeKey = cacheKey.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
  if (safeKey.isEmpty || safeKey == '.' || safeKey == '..') {
    throw ArgumentError.value(cacheKey, 'cacheKey', 'Invalid cache key.');
  }
  return '${safeKey}_${zenoraOfflineCacheDigest(url.trim())}';
}
final Map<String, DateTime> _lastZenoraCachePrune = <String, DateTime>{};
Future<void> pruneZenoraDiskCache({
  required Directory directory, required int maxBytes, required String keepPath,
  Duration stalePartAge = const Duration(hours: 24),
  Duration pruneInterval = const Duration(hours: 6),
}) async {
  try {
    if (!await directory.exists()) return;
    final now = DateTime.now(), staleBefore = now.subtract(stalePartAge);
    final entries = <({File file, int size, DateTime modified})>[];
    var total = 0;
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File) continue;
      try {
        final stat = await entity.stat();
        if (entity.path.endsWith('.part')) {
          if (stat.modified.isBefore(staleBefore)) await entity.delete();
          continue;
        }
        entries.add((file: entity, size: stat.size, modified: stat.modified));
        total += stat.size;
      } catch (_) {}
    }
    final last = _lastZenoraCachePrune[directory.path];
    if (total <= maxBytes || (last != null && now.difference(last) < pruneInterval)) return;
    _lastZenoraCachePrune[directory.path] = now;
    entries.sort((a,b) => a.modified.compareTo(b.modified));
    for (final entry in entries) {
      if (total <= maxBytes || entry.file.path == keepPath) continue;
      try { await entry.file.delete(); total -= entry.size; } catch (_) {}
    }
  } catch (_) {}
}
