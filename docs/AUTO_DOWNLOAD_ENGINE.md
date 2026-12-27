# Automatic media download

Telware's automatic-download settings are local to the Android application.
They are stored in the zenora-auto-download-settings Hive box. They are not
read from or written to user_profiles, Web settings, or any API preference
endpoint.

## Policy model

- Mobile data, Wi-Fi and roaming have separate enable switches.
- Each network has independent toggles for photos, videos, video notes, GIFs,
  documents and music.
- Voice messages are handled as a small-media type when that network profile
  is enabled.
- Low / Medium / High presets provide separate file-size limits per network.
- Roaming starts conservatively with photos and voice; users may enable other
  media types with the roaming profile's own limits.
- Unknown-size videos and documents are kept manual. Unknown-size voice
  messages are eligible because they are typically small.

## Execution

ZenoraAutoDownloadCoordinator classifies incoming media and checks the
current network, per-network media switches and size limits. It deduplicates
by cache key and processes at most three jobs concurrently. It uses the
existing authenticated ZenoraApiClient and ZenoraMediaTransferManager for
protected downloads and durable cache writes.

Android ConnectivityManager is the native source of network changes. A
network transition or app resume re-evaluates queued and active work. A job
that becomes disallowed is cancelled and kept eligible for a later network
change. Manual downloads remain available regardless of auto-download policy.

Automatic music and video-note downloads cache the file without starting
playback. Outgoing messages are never auto-downloaded.

## Tests

Run:

    flutter test test/core/services/zenora_auto_download_coordinator_test.dart
