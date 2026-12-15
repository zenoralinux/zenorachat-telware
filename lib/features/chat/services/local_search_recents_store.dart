import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:telware_cross_platform/features/chat/models/search_recent_entry.dart';

/// Local-only history of search results the user explicitly opened.
///
/// This store is intentionally device-local; it does not call or synchronize
/// with the Zenora API.
class LocalSearchRecentsStore {
  static const String boxName = 'local-search-recents';
  static const int maxEntries = 20;

  final Box<String> _box;
  final String _itemsKey;

  LocalSearchRecentsStore(
    this._box, {
    required String scopeId,
  }) : _itemsKey = 'clicked-results:${scopeId.trim()}';

  static LocalSearchRecentsStore? tryCreate({required String scopeId}) {
    if (scopeId.trim().isEmpty || !Hive.isBoxOpen(boxName)) return null;
    return LocalSearchRecentsStore(
      Hive.box<String>(boxName),
      scopeId: scopeId,
    );
  }

  List<SearchRecentEntry> read() {
    final raw = _box.get(_itemsKey);
    if (raw == null || raw.trim().isEmpty) {
      return const <SearchRecentEntry>[];
    }

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const <SearchRecentEntry>[];

      final entries = <SearchRecentEntry>[];
      for (final value in decoded) {
        if (value is! Map) continue;
        final entry = SearchRecentEntry.fromMap(value);
        if (entry.id.isEmpty ||
            entry.title.trim().isEmpty ||
            !<String>{'user', 'room'}.contains(entry.kind)) {
          continue;
        }
        entries.add(entry);
      }
      return List<SearchRecentEntry>.unmodifiable(entries.take(maxEntries));
    } catch (_) {
      // A malformed or older local snapshot must never prevent search opening.
      return const <SearchRecentEntry>[];
    }
  }

  Future<List<SearchRecentEntry>> record(SearchRecentEntry entry) async {
    if (entry.id.trim().isEmpty || entry.title.trim().isEmpty) {
      return read();
    }

    final next = read()
        .where((current) => current.storageKey != entry.storageKey)
        .toList(growable: true);
    next.insert(0, entry);
    if (next.length > maxEntries) {
      next.removeRange(maxEntries, next.length);
    }

    await _box.put(
      _itemsKey,
      jsonEncode(next.map((item) => item.toMap()).toList(growable: false)),
    );
    return List<SearchRecentEntry>.unmodifiable(next);
  }

  Future<List<SearchRecentEntry>> remove(String storageKey) async {
    final next = read()
        .where((entry) => entry.storageKey != storageKey)
        .toList(growable: false);
    await _box.put(
      _itemsKey,
      jsonEncode(next.map((item) => item.toMap()).toList(growable: false)),
    );
    return List<SearchRecentEntry>.unmodifiable(next);
  }

  Future<void> clear() => _box.delete(_itemsKey);
}
