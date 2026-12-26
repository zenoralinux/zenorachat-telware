# Local Sticker Preview Engine

Telware creates sticker skeleton previews on-device. The Web/API sticker catalogue remains the source of sticker metadata and original media URLs; it is not asked to generate or serve a special skeleton image.

## Pipeline

- WEBP, GIF and supported raster stickers are decoded locally in an isolate. The first frame is resized proportionally to a maximum 200px edge and encoded as PNG so the source alpha channel is retained.
- WEBM stickers are rendered through the Android FVP-backed video player. The first decoded Flutter frame is captured from the transparent render surface and stored as PNG.
- TGS and raw Lottie JSON stickers are decoded locally by Lottie. The initial composition frame is captured from the Flutter render surface and stored as PNG.
- `StickerAlphaSkeleton` reads only a local PNG preview and applies an alpha-masked shimmer. There is no network placeholder URL and no generic fixed silhouette.

## Cache

Preview images live in the application support directory under `zenora-stickers/previews`. The cache identity includes the original file path, byte length and modification time, so replacing a source file invalidates its saved preview. Preview output is limited to 200px on the longest edge and 1MiB. Cache pruning starts above 48MiB and targets 40MiB.

## UI integration

The same `StickerLocalMediaRenderer` is used by chat message bubbles and the sticker picker. Sticker pack entries download/cache their original source lazily as the grid builds visible items. Existing authenticated sticker catalogue, preferences and send-message endpoints are unchanged.

The server-side media derivatives used by the Web client are intentionally untouched. The local skeleton pipeline does not depend on them.
