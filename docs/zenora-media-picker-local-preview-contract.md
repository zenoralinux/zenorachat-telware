# Zenora media picker local-preview contract

## Scope

The native Sticker and GIF pickers own their presentation state. The existing
Emoji page, composer panel sizing, tab integration, and send callbacks remain
unchanged.

## Preview generation

Picker previews are generated on the device. The picker obtains the original
sticker/GIF file from its catalog URL, stores that original in an account-scoped
application-support cache, and creates a small poster locally:

- WebP and GIF: decode the local source in a background isolate, take its first
  frame, resize to a maximum 192-pixel edge, and encode a PNG poster.
- WebM / MP4: extract a local frame through the Android video-thumbnail
  decoder and store a JPEG poster.
- A poster is never requested from the Zenora API. The native picker ignores
  catalog preview URLs and uses only the original source URL or an existing
  local source file.
- The API contract remains limited to the catalog, saved GIF list, Tenor search
  results and original media. No preview/poster endpoint or server derivative
  is introduced.
- The first GIF tab uses the API's default Tenor featured feed with cursor pagination; it adds no search field, Trending section, or categories.

## Resource policy

- Source files larger than 24 MiB are rejected from the picker preview path.
- Identical in-flight source downloads and poster jobs are deduplicated.
- Picker posters and downloaded originals are isolated by a hash of the active
  Zenora PHP session token.
- Cache cleanup runs periodically, removes entries older than 30 days and
  bounds the active account cache to roughly 160 MiB.
- Only two animated sticker/GIF tiles may own animation/decoder slots at once.
  A tile must be at least 45% visible before it can request a slot.
- Leaving the viewport, hiding the app, or disposing a tile stops playback
  and releases its decoder slot.
- There are no shimmer/skeleton widgets in either new picker grid. Before the
  local poster is ready, the tile remains empty.

## API integration

StickerRepository and GifRepository continue to use the shared
ZenoraApiClient, including its PHP cookie and CSRF session handling. Sticker
Recent remains recorded by the existing server-side successful message-send
path; the picker does not create a duplicate Recent endpoint.

## Verification

media_animation_coordinator_test.dart verifies the two-animation ceiling,
waiting promotion and cancellation. GitHub Actions also runs the existing
sticker/GIF model tests and Flutter analyzer against the rebuilt picker files.
