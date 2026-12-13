# ZenoraChat room type management — Stage 2

## Scope

Stage 2 replaces the inline Public/Private switch in the room profile editor with a dedicated Telegram-style page for groups and channels. The existing members screen and membership-management flow are not changed.

## Navigation

- Room profile editor: the `Group Type` or `Channel Type` row opens `/room-type`.
- Private invite management: the private state links to `/room-invite-links`.
- Returning from the nested page refreshes the authoritative room profile and the chat list so a saved visibility change does not leave a stale header or cached room state.

## Public state

- A dedicated Public option explains discoverability and public username access.
- Username input is normalized to lowercase and checked against the shared Web rule: 4–32 characters, begins with an English letter, contains only English letters, digits or underscores, and does not end with an underscore.
- Availability is debounced and verified by `room_username_check.php`; final uniqueness and permission checks remain server-authoritative.
- Done is enabled only for dirty, valid state. Unchanged current usernames remain valid without being treated as conflicts.
- Availability requests are generation-scoped: changing visibility or username invalidates stale in-flight responses.
- The form is locked before the final server-side availability check and remains locked until the atomic update and canonical profile refresh finish.
- The UI copies the actual available identifier format (`@username`) rather than inventing a public URL route that the Web contract does not expose.

## Private state and invitation links

- Private state explains that the room is excluded from public search and discovery.
- The Web API intentionally clears `room_chat_id` when a room becomes private. Returning to Public therefore requires selecting a new available username; the page warns about this before saving.
- Invite links are loaded and managed through the real `room_invites.php` contract:
  - GET lists active invite links.
  - POST `action=create` creates links with optional label, expiry, usage limit and approval requirement.
  - POST `action=revoke` revokes a link and cancels pending requests created through it.
- Invite URLs are constructed only from the actual returned 48-character bearer token, using the Web application's `?joinchat=<token>` format.
- Some deployments cannot recover existing invite tokens if a strong `app_key` is not configured. In that case the server returns no token for an existing link; the UI does not fabricate one and explains that a newly created link must be copied immediately when it is not recoverable.

## API and authorization

- Room snapshot: `room_profile_get.php`.
- Username availability: `room_username_check.php`.
- Atomic visibility + username update: `room_visibility_update.php`.
- Invite list/create/revoke: `room_invites.php`.
- Every mutating request uses the existing PHP cookie session and CSRF helper, including one refresh/retry for HTTP 419.
- Visibility and invite operations remain owner / main-site-admin only (`can_manage=1`). Delegated Change Info access does not imply room visibility or invite management.

## Error and state handling

- Server-confirmed visibility and username are kept separately from selected values.
- A failed save reloads the room profile and restores the server-confirmed selection.
- The save response is validated against room ID, visibility, username and username-enabled state; the profile is fetched again and compared before success is reported.
- Invite bearer tokens are accepted only in the server's 48-character hexadecimal format; no URL is constructed from missing or malformed tokens.
- The chat list is refreshed after a confirmed change, and the parent room information screen refreshes after returning from nested room settings.
- Loading, permission denial, availability checks, failed API calls and empty invite lists have explicit UI states.

## Acceptance checks

1. Owner opens Edit Group / Edit Channel and sees a row with the current type, not an inline switch.
2. Tapping the row opens a dedicated page with Public and Private radio cards and Telegram-style explanatory copy.
3. Public mode validates usernames locally and with Zenora; Done remains disabled for invalid or unavailable names.
4. A Public username change saves through the atomic visibility API and refreshes the parent room snapshot.
5. Selecting Private shows the access explanation and warns that saving removes the public username.
6. Private mode exposes Manage Invite Links; create/copy/revoke uses real API responses only.
7. Revoked, expired and exhausted invite state is shown without exposing unavailable bearer tokens.
8. Non-owners and delegated Change Info managers cannot enter visibility or invite management.
9. Existing Members page remains untouched.
