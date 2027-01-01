import 'package:flutter/material.dart';
import 'package:telware_cross_platform/core/theme/palette.dart';
import 'package:telware_cross_platform/core/theme/zenora_theme_colors.dart';
import 'package:telware_cross_platform/features/chat/models/sticker_models.dart';
import 'package:telware_cross_platform/features/chat/repository/sticker_repository.dart';
import 'package:telware_cross_platform/features/chat/view/widget/sticker_media_preview.dart';

class StickerPackSheet {
  static Future<void> show({
    required BuildContext context,
    required String stickerName,
    StickerCatalog? catalog,
    required Future<bool> Function(String stickerName) onSendSticker,
  }) async {
    final repository = StickerRepository();
    final catalogFuture = catalog == null
        ? repository.loadCatalog()
        : Future<StickerCatalog>.value(catalog);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: ZenoraThemeColors.of(context).surface,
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
                      Icon(Icons.cloud_off_outlined, size: 32),
                      const SizedBox(height: 10),
                      Text('Could not load sticker pack information.'),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text('Close'),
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
                      Icon(Icons.info_outline, size: 32),
                      const SizedBox(height: 8),
                      Text('Sticker pack not found.'),
                      TextButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text('Close'),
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
    final next = List<String>.from(_preferences.enabledPacks);
    if (enabled) {
      next.remove(widget.pack.slug);
    } else {
      next.add(widget.pack.slug);
    }
    try {
      final saved = await widget.repository.savePreferences(
        _preferences.copyWith(enabledPacks: next),
      );
      if (mounted) setState(() => _preferences = saved);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save pack changes to the server.')),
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
        Navigator.of(context).pop();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not send sticker.')),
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
                color: ZenoraThemeColors.of(context).secondaryText.withOpacity(.35),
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
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${stickers.length} stickers',
                          style: TextStyle(fontSize: 12, color: ZenoraThemeColors.of(context).secondaryText.withOpacity(.75)),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close),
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
                  Text('${stickers.length}', style: TextStyle(color: ZenoraThemeColors.of(context).secondaryText.withOpacity(.75))),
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
                          color: ZenoraThemeColors.of(context).surfaceSecondary,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: _sending ? null : () => _send(sticker),
                            child: Padding(
                              padding: const EdgeInsets.all(7),
                              child: StickerMediaPreview(
                                url: sticker.url,
                                animated: sticker.isAnimatedVideo,
                                isActive: true,
                                placeholderUrl: sticker.previewUrl,
                                cacheKey: 'sticker-pack-detail:' + sticker.name,
                                maxPixelDimension: 176,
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
