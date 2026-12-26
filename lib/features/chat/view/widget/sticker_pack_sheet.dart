import 'dart:async';

import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_media_preview.dart';
import 'package:telware_cross_platform/features/chat/utils/sticker_media_utils.dart';

Future<StickerCatalog> _loadPackCatalogForDisplay(
  StickerRepository repository,
) async {
  final cached = await repository.loadCachedCatalog();
  if (cached != null) {
    // Show the last complete catalogue immediately. Refresh it without
    // blocking the sheet's first frame.
    unawaited(
      repository.loadCatalog().then<void>((_) {}).catchError((Object error) {
        debugPrint('Sticker pack catalogue refresh failed: $error');
      }),
    );
    return cached;
  }
  return repository.loadCatalog();
}

class StickerPackSheet {
  static Future<void> show({
    required BuildContext context,
    required String stickerName,
    required Future<bool> Function(String stickerName) onSendSticker,
  }) async {
    final repository = StickerRepository();
    final catalogFuture = _loadPackCatalogForDisplay(repository);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Palette.secondary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) => FutureBuilder<StickerCatalog>(
        future: catalogFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const SafeArea(
              child: SizedBox(height: 260, child: Center(child: CircularProgressIndicator())),
            );
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return SafeArea(
              child: SizedBox(
                height: 250,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 32),
                      const SizedBox(height: 10),
                      const Text('Could not load sticker pack information.'),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          final catalog = snapshot.data!;
          final pack = catalog.findPackForSticker(stickerName);
          if (pack == null) {
            return SafeArea(
              child: SizedBox(
                height: 230,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.info_outline, size: 32),
                      const SizedBox(height: 8),
                      const Text('Sticker pack not found.'),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return _StickerPackDetail(
            catalog: catalog,
            pack: pack,
            repository: repository,
            onSendSticker: onSendSticker,
          );
        },
      ),
    );
  }
}

class _StickerPackDetail extends StatefulWidget {
  const _StickerPackDetail({
    required this.catalog,
    required this.pack,
    required this.repository,
    required this.onSendSticker,
  });

  final StickerCatalog catalog;
  final StickerPack pack;
  final StickerRepository repository;
  final Future<bool> Function(String stickerName) onSendSticker;

  @override
  State<_StickerPackDetail> createState() => _StickerPackDetailState();
}

class _StickerPackDetailState extends State<_StickerPackDetail> {
  late StickerPreferences _preferences = widget.catalog.preferences;
  bool _saving = false;
  bool _sending = false;

  Future<void> _togglePack() async {
    if (_saving) return;
    setState(() => _saving = true);
    final enabled = _preferences.enabledPacks.contains(widget.pack.slug);
    try {
      final saved = await widget.repository.setPackEnabled(
        widget.pack.slug,
        enabled: !enabled,
      );
      if (mounted) setState(() => _preferences = saved);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not save pack changes to the server.')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _send(StickerItem sticker) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final sent = await widget.onSendSticker(sticker.name);
      if (!mounted) return;
      if (sent) {
        try {
          await widget.repository.recordRecentSticker(sticker.name);
        } catch (error) {
          debugPrint('Could not persist recent sticker: $error');
        }
        if (!mounted) return;
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Could not send sticker.')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final installed = _preferences.enabledPacks.contains(widget.pack.slug);
    final stickers = widget.pack.sendableStickers;
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .78,
        child: Column(
          children: [
            const SizedBox(height: 11),
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: Palette.accentText.withOpacity(.35),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 15, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.pack.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${stickers.length} stickers',
                          style: TextStyle(fontSize: 12, color: Palette.accentText.withOpacity(.75)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _saving ? null : _togglePack,
                  icon: _saving
                      ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(installed ? Icons.remove_circle_outline : Icons.add_circle_outline),
                  label: Text(installed ? 'Remove Pack from My Stickers' : 'Add Pack to My Stickers'),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text('Stickers in this Pack', style: TextStyle(fontWeight: FontWeight.w700)),
                  ),
                  Text('${stickers.length}', style: TextStyle(color: Palette.accentText.withOpacity(.75))),
                ],
              ),
            ),
            Expanded(
              child: stickers.isEmpty
                  ? const Center(child: Text('No sendable stickers in this pack.'))
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 4, 12, 16),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: stickers.length,
                      itemBuilder: (context, index) {
                        final sticker = stickers[index];
                        return Material(
                          color: Palette.trinary,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: _sending ? null : () => _send(sticker),
                            child: Padding(
                              padding: const EdgeInsets.all(7),
                              child: StickerMediaPreview(
                                key: ValueKey<String>('pack-detail:${sticker.name}'),
                                url: sticker.url,
                                animated: sticker.isAnimatedVideo,
                                placeholderUrl: sticker.previewUrl.isNotEmpty
                                    ? sticker.previewUrl
                                    : stickerPreviewUrlFromMediaUrl(sticker.url),
                                cacheIdentity: sticker.name,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
