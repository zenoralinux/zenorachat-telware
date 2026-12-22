# Upload scheduling and capacity ownership

## Telware-local queue

Telware is responsible for normal upload scheduling inside the app process:

- Up to 3 active transfers.
- A soft reservation budget of 768 MiB across active transfers.
- A single file larger than the soft budget may run alone.
- FIFO waiters are released as transfers complete or fail.
- Upload tokens and cleanup state remain persisted locally so interrupted transfers can be recovered after authentication.

These values are app-local policy. They are not intended to mirror server session counts or storage quotas.

## Shared API contract

The Web client also uses the chunked upload endpoint. Keep these shared operations intact:

`init`, `chunk`, `finish`, `consume`, and `cancel`.

The endpoint remains responsible for token ownership, room binding and permission checks, MIME/content validation, assembling the final upload, linking it to the message, and safe orphan cleanup. Telware additionally uses `heartbeat` and `reconcile` for mobile lease renewal and abandoned-session recovery.

The unused `inspect` operation is not part of the client contract and has been removed.

## Server emergency guardrails

The API branch provides configurable per-account emergency staging ceilings, separate from the Telware queue:

- 12 active sessions.
- 4 GiB reserved bytes.
- 512 MiB minimum free space on the temporary filesystem before a new reservation.

The defaults are in `config/config.php` in the Web/API repository and can be adjusted to match the hosting plan. These emergency limits are separate from the administrator-configured per-file and per-album size limits.

## Administrator-configured upload sizes

Telware does not mirror or cache an independently configured administrator limit. The current shared API already enforces the active per-file limit during `upload_chunk.php` `init`, before it accepts the first file chunk. A rejected request returns `TOO_LARGE` with `max_bytes`.

Photo/video album totals are preflighted by `album_upload_batch_create.php` before any album item begins transferring. A rejected album returns `ALBUM_TOO_LARGE` with `max_bytes`. Telware translates both responses into user-facing messages containing the actual limit returned by the API.

The 1 GiB value used by the local picker is only the API's absolute application ceiling, not the current administrator setting. It replaces the stale 5 MiB client-only cap. The server remains authoritative, so no additional Web/API endpoint or settings cache is required.

PHP request-size adaptation, MIME allowlists, and authorization checks remain enforced by the API. Deploying the existing Web/API branch that contains the upload-limit enforcement is required; no new Web/API release is needed for this Telware-side change.
