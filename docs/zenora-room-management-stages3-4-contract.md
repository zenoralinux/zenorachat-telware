# ZenoraChat room management — Stages 3 and 4

This release continues from `feat/zenora-telware-admin-change-info-stage1-20261213`. It keeps the existing native Telware management screens; no extra route, page, WebView or replacement UI is introduced.

## Stage 3 — Invite links and join requests

- The existing Invite Links screen reads `pending_requests` from `room_invites.php` and displays the queue in the same page, above the active links.
- `room_join_requests.php` is read using its ascending `after_id` cursor, bounded page size and server-provided `next_cursor`. The client does not send `before_id`.
- Each request shows server-provided display name, username, avatar and requested timestamp, with explicit Approve and Decline actions.
- Approve and decline use the existing cookie-session + CSRF form transport. After a decision, the app refreshes the authoritative pending count and first request page.
- Request pagination loads additional rows as the existing scroll view nears its end. Pull-to-refresh refreshes invite links and requests.
- Revoking an invite continues to use the Web contract, which cancels pending requests created through that invite. The client refreshes the count/list after revocation.
- If the requests endpoint is temporarily unavailable, active invite-link management remains usable and the Join Requests section exposes retry instead of showing a false empty state.

## Stage 4 — Discussion group and room deletion

- Channel owners see a Discussion Group row on the existing management home. The current link and eligible groups are loaded from `channel_group_link_get.php`.
- The selection sheet is an in-place bottom sheet, not a new page. It offers only server-returned groups, shows member counts, supports replacing the existing link, and supports disconnect with `group_room_id=0`.
- The current Web contract is owner-scoped: the channel and selected group must have the same owner. The mobile UI does not offer a group the server would reject.
- Owners and main site admins see a Danger Zone row for supported groups/channels when `can_manage=1`. Deletion requires typing the exact current server-side room name.
- The delete request uses `room_delete.php`; the server independently verifies authorization/name confirmation, removes room records/relationships, and performs reference-aware media cleanup. On success, the app refreshes the chat list and returns Home.
- Deleting a linked room relies on the Web deletion endpoint to remove either side of the channel/group relationship; the client does not issue a second unlink request after deletion.

## API deployment

Deploy Web branch `fix/zenora-admin-change-info-permission-20261213` to `miladalizadw.ir/telegram` before using these additions. It must include:

- `api/room_join_requests.php`
- `api/room_invites.php`
- `api/channel_group_link_get.php`
- `api/channel_group_link_update.php`
- `api/room_delete.php`
- shared room privacy, channel-group-link and media-cleanup helpers.

The endpoints remain authoritative. Client-side checks are presentation only and do not replace server authorization.

## Verification

- Contract tests cover pending-count parsing, request cursor parsing, owner-scoped discussion-group access, supported room deletion types and linked-group snapshot parsing.
- Flutter analysis and tests run on the new branch.
- The Android release workflow verifies endpoint wiring before compiling the arm64-v8a APK and includes the backend deployment prerequisite in release notes.
