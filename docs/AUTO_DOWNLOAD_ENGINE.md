# Automatic media download

ZenoraChat keeps automatic-download settings local to the Android application.
They are stored in the `zenora-auto-download-settings` Hive box and are not
synchronized with Web, user-profile settings or API preference endpoints.

## Unified policy

- One master switch enables or disables automatic media downloads.
- Photos, videos, video messages, GIFs, voice messages, music and files each
  have one shared toggle.
- Low / Medium / High is one size preset shared across every connection:
  - Video, video messages and GIFs: 10 / 30 / 200 MiB.
  - Files and music: 1 / 10 / 100 MiB.
  - Voice messages: 20 MiB; unknown-size voice records remain eligible.
  - Photos do not require size metadata.
- Mobile data, Wi-Fi and roaming use the same policy. The coordinator only
  distinguishes connected from offline; roaming is intentionally not excluded.
- Album children are evaluated individually using their photo/video media kind.
- Unknown-size videos and files remain manual to avoid unexpected large
  transfers.

## Settings migration

The new policy is stored under `policy-v2`. When no v2 value exists, the
coordinator migrates the former per-network `policy-v1` data once:
- Master enable is on when at least one previous network profile was enabled.
- Each media toggle is merged with OR across previously enabled profiles.
- The lowest selected size preset among enabled profiles is retained.
- When every old profile was disabled, the new master switch stays disabled.

The settings remain device-local; no Web/API schema or user-profile sync is used.

## Execution

`ZenoraAutoDownloadScanner` scans each complete loaded message snapshot,
independent of lazy ListView children. It plans incoming photos, each item in a
mixed album, videos, video messages, voice, music, documents and GIFs.
Outgoing and upload-pending messages are excluded.

The scanner is the sole owner of automatic download jobs. Message row widgets
do not submit background work and therefore cannot accidentally make a task
depend on a recycled widget's mounted lifecycle. The coordinator deduplicates
by the same durable cache keys used by media widgets and runs at most three
jobs concurrently.

Standard media transfers use the shared authenticated
`ZenoraMediaTransferManager` and durable media cache. Video messages use the
dedicated durable Video Note cache. After successful transfer, the scanner
updates the in-memory message path when the originating conversation is still
mounted; otherwise the next message render restores the verified cache file.

Android ConnectivityManager remains the connectivity source. Network type is
normalized to online/offline only: mobile data, Wi-Fi and roaming are
equivalent. A real offline transition cancels active transfers safely and
preserves queued eligibility. The coordinator re-evaluates on connectivity
events, app resume and a periodic refresh. Failed transfers use exponential
backoff (5, 10, 20, 40, 80 seconds, then 5 minutes). A user-cancelled task is
not automatically restarted during the current app session.

Manual download actions remain available regardless of the automatic-download
master switch or media policy.

## Tests

Run:

    flutter test test/core/services/zenora_auto_download_coordinator_test.dart
    flutter test test/features/chat/services/zenora_auto_download_scanner_test.dart
