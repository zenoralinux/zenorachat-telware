import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:telware_cross_platform/core/services/zenora_offline_cache_utils.dart';
void main() {
  group('offline cache identities', () {
    test('digest and search key are stable but preserve non-Latin queries', () {
      expect(zenoraOfflineCacheDigest('alpha'), zenoraOfflineCacheDigest('alpha'));
      expect(zenoraOfflineSearchCacheKey(namespace:'people',identity:'سلام'),
          isNot(zenoraOfflineSearchCacheKey(namespace:'people',identity:'درود')));
    });
    test('transfer identity separates accounts and URLs', () {
      final first=zenoraScopedTransferKey(accountScope:'a',cacheKey:'m7',url:'https://x/a');
      expect(first,zenoraScopedTransferKey(accountScope:'a',cacheKey:'m7',url:'https://x/a'));
      expect(first,isNot(zenoraScopedTransferKey(accountScope:'b',cacheKey:'m7',url:'https://x/a')));
      expect(first,isNot(zenoraScopedTransferKey(accountScope:'a',cacheKey:'m7',url:'https://x/b')));
    });
    test('protected media identity changes when URL changes', () {
      expect(zenoraProtectedMediaCacheKey(cacheKey:'voice-1',url:'https://a/x'),
          isNot(zenoraProtectedMediaCacheKey(cacheKey:'voice-1',url:'https://a/y')));
    });
  });
  test('pruner deletes stale partials and trims least-recently-used files', () async {
    final directory=await Directory.systemTemp.createTemp('zenora-cache-test-');
    try {
      final old=File('${directory.path}/old.bin'), fresh=File('${directory.path}/new.bin'),
          part=File('${directory.path}/stale.part');
      await old.writeAsBytes(List<int>.filled(8,1));
      await fresh.writeAsBytes(List<int>.filled(8,2));
      await part.writeAsBytes([1,2,3]);
      final now=DateTime.now();
      await old.setLastModified(now.subtract(const Duration(days:3)));
      await fresh.setLastModified(now.subtract(const Duration(days:1)));
      await part.setLastModified(now.subtract(const Duration(days:2)));
      await pruneZenoraDiskCache(directory:directory,maxBytes:8,keepPath:fresh.path,pruneInterval:Duration.zero);
      expect(await fresh.exists(),isTrue);
      expect(await old.exists(),isFalse);
      expect(await part.exists(),isFalse);
    } finally { await directory.delete(recursive:true); }
  });
}
