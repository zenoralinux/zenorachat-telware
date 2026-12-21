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

The defaults are in `config/config.php` in the Web/API repository and can be adjusted to match the hosting plan. File-size limits, PHP request-size adaptation, MIME allowlists, and authorization checks remain enforced by the API.

Deploying the API branch to the live Web/API host is required for these server-side emergency settings to take effect. The Telware APK continues to use the shared upload protocol and remains compatible with existing API deployments.
