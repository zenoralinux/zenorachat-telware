# Zenora media lifecycle and offline picker cache

This branch keeps the existing Telware chat UI, message model, media endpoints and upload contracts.

## Playback lifecycle

- Animated GIF/WebM previews share one process-wide playback pool with at most two active native players.
- A player is created only after its tile has remained visible above the visibility threshold.
- Leaving the visible region cancels a queued reservation or disposes the active controller.
- Sticker Lottie animations run only while the containing message is visible.
- GIF picker tiles are poster-only; opening the picker never downloads every saved GIF original.

## Transfer and image memory

- Static preview cache misses are deduplicated and limited to four concurrent downloads.
- LRU pruning is bounded to one maintenance pass per minute and retains the existing 512 MiB preview cache ceiling.
- Sticker raster decoding is constrained to the intended 200 dp display surface.
- Chat photo bubbles prefer the existing server preview derivative; full originals remain available to the media viewer. Legacy records without a preview use a bounded decode width.

## Offline catalog behavior

- Sticker catalog JSON and saved-GIF metadata are persisted in Hive and partitioned by a non-secret hash of the authenticated local session identity.
- Pickers paint the last successful local snapshot before attempting an online refresh.
- A failed refresh does not discard a usable cached catalog.
- Confirmed preference changes and saved-GIF removals update the local snapshot.
- Original downloaded media files are not automatically deleted by this branch; the existing durable-download behavior is preserved.

## Compatibility

- Android continues using the existing Zenora cookie/CSRF session and PHP API endpoints.
- The companion API branch `perf/zenora-gif-preview-metadata-20270101` adds an optional `thumbnail_url` field to `gifs_list.php`. It is backward-compatible and gives the Android GIF picker a static poster. Deploy that branch alongside this Android release for the poster optimization.
- Existing GIF imports, upload IDs, message sending and media viewer paths are unchanged.
