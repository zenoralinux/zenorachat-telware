import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_appearance_repository.dart';

final zenoraAccentColorProvider =
    StateNotifierProvider<ZenoraAccentColorNotifier, Color>(
  (ref) => ZenoraAccentColorNotifier(),
);

class ZenoraAccentColorNotifier extends StateNotifier<Color> {
  ZenoraAccentColorNotifier() : super(Palette.neutralAction);

  int _requestGeneration = 0;

  void _apply(Color color) {
    Palette.setAccent(color);
    state = color;
  }

  Future<void> refreshForUser(int userId) async {
    if (userId <= 0) return;
    final generation = ++_requestGeneration;
    final repository = ZenoraAppearanceRepository.instance;

    // This Telware client currently runs its native UI in dark mode. The
    // server resolves "system" against this explicit client brightness.
    const clientMode = 'dark';
    final cached = repository.readCachedAccentColor(
      userId,
      clientMode: clientMode,
    );
    _apply(cached ?? Palette.neutralAction);

    try {
      final serverColor = await repository.fetchAndCacheAccentColor(
        userId,
        clientMode: clientMode,
      );
      if (!mounted || generation != _requestGeneration) return;
      _apply(serverColor);
      debugPrint(
        'Zenora appearance accent synchronized for account $userId.',
      );
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      // Preserve a valid cache for this same account when offline. With no
      // account cache, remain neutral instead of showing the old app accent.
      if (cached == null) _apply(Palette.neutralAction);
      debugPrint('Zenora appearance sync failed for account $userId: $error');
    }
  }

  void resetToNeutral() {
    _requestGeneration++;
    Palette.resetAccent();
    state = Palette.neutralAction;
  }
}
