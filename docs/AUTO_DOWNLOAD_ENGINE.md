# Automatic media download

Telware's automatic-download settings are local to the Android application.
They are stored in the zenora-auto-download-settings Hive box. They are not
read from or written to user_profiles, Web settings, or any API preference
endpoint.

## Policy model

- Mobile data, Wi-Fi and roaming have separate enable switches, all OFF by default.
- Existing policy-v1 installs are migrated once to policy-v2 with all three
  network master switches OFF; media-type preferences and size presets remain.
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

ZenoraAutoDownloadScanner only considers message bubbles that remain at
least 50% visible for 300 ms. Messages built in the ListView cache extent,
messages outside the viewport, and messages merely loaded from history are
not eligible. A queued task cannot start after its message leaves the viewport;
a transfer that has already started is allowed to finish. The central scanner
and each media bubble use one shared transfer key with duplicate observer
downloads disabled, so only one network transfer owns a key at a time. An album is treated
as one visible bubble and its attachments share the same visibility gate.
Incoming and outgoing messages are both eligible. A valid local file is skipped
before scheduling; this lets the sender avoid a duplicate transfer while other
signed-in devices download the same outgoing media when it is first viewed. It plans photos, each item in
a mixed album, videos, voice, music, documents, GIFs and video notes. Each
planned task uses the same durable cache key as its media widget.

ZenoraAutoDownloadCoordinator checks the current network, per-network media
switches and size limits. It deduplicates by cache key and processes at most
three jobs concurrently. Visible media widgets attach to the same in-flight
transfer to receive progress; a second network transfer is not started.
Downloads use the authenticated ZenoraApiClient and
ZenoraMediaTransferManager, with the dedicated durable Video Note cache.

Android ConnectivityManager is the native source of network changes. A
network transition, app resume or periodic network refresh re-evaluates queued
and active work. Network-policy cancellation preserves eligibility for a
later allowed network. A user-cancelled task is suppressed from automatic
restart for the current app session. Failed transfers are retried with the
periodic re-evaluation path. Diagnostic logs identify the room, message,
media kind, network and skip/failure decision.

Automatic music and video-note downloads cache the file without starting
playback. Outgoing media is downloaded only when the current device does not
already have a valid local file. Manual downloads remain available regardless
of auto-download policy.

## Tests

Run:

    flutter test test/core/services/zenora_auto_download_coordinator_test.dart
    flutter test test/features/chat/services/zenora_auto_download_scanner_test.dart
