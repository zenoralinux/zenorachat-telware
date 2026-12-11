# Profile update diagnostics

When saving **Profile Info** fails, the app opens a diagnostic dialog instead of showing only `PROFILE_UPDATE_FAILED`.

The report can be copied with **Copy details** or selected directly from the dialog. It contains:

- The profile update endpoint path and sanitized request URL.
- HTTP status, Dio transport error type, and response content type.
- The API error code and a short, filtered server response when available.
- A transport message when the request never received an HTTP response.

The report deliberately excludes submitted profile fields, request headers, cookies, CSRF values, and arbitrary response fields. Query strings and URL fragments are removed, sensitive response keys are filtered, and long response text is truncated.

## How to collect a report

1. Install the APK from the release built for this branch.
2. Open **Settings → Profile Info**.
3. Change the name or bio and tap Save.
4. When the failure dialog appears, tap **Copy details**.
5. Paste the copied report into the project support conversation, or send a screenshot of the dialog.

## Interpreting common results

- **HTTP status: 500** — the PHP endpoint or its database-side operation failed. The API error or response excerpt should identify the failing area when the server returns one.
- **HTTP status: 401 / 403** — authentication or request authorization was rejected.
- **HTTP status: 419** — the CSRF/session contract was rejected after the client's one-time token refresh retry.
- **HTTP status: no response** — no HTTP response reached the app; check network, DNS, TLS, or server availability.
- **HTTP status: 200 with an API error** — the endpoint responded, but its JSON payload reported that the update did not succeed.

This diagnostic is specific to the **Profile Info → Save** operation. It does not change the Telware UI or the backend API contract.
