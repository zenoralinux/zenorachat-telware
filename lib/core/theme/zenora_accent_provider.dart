import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_appearance_repository.dart';

final zenoraAccentColorProvider =
    StateNotifierProvider<ZenoraAccentColorNotifier, Color>(
  (ref) => ZenoraAccentColorNotifier(),
);

class ZenoraAccentColorNotifier extends StateNotifier<Color> {
  ZenoraAccentColorNotifier() : super(Palette.defaultAccent);

  int _requestGeneration = 0;

  void _apply(Color color) {
    Palette.setAccent(color);
    state = color;
  }

  Future<void> refreshForUser(int userId) async {
    if (userId <= 0) return;
    final generation = ++_requestGeneration;
    final repository = ZenoraAppearanceRepository.instance;

    // Apply this account's last known server color immediately, then refresh
    // it from the authenticated endpoint. Another account's cache is never
    // shown while the new account is loading.
    final cached = repository.readCachedAccentColor(userId);
    _apply(cached ?? Palette.defaultAccent);

    try {
      final serverColor = await repository.fetchAndCacheAccentColor(userId);
      if (!mounted || generation != _requestGeneration) return;
      _apply(serverColor);
    } catch (error) {
      // Keep the account-specific cached color (or the original fallback)
      // when the network is unavailable or the session has expired.
      debugPrint('Zenora appearance refresh deferred: $error');
    }
  }

  void resetToDefault() {
    _requestGeneration++;
    Palette.resetAccent();
    state = Palette.defaultAccent;
  }
}
