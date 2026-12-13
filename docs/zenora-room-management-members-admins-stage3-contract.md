# ZenoraChat — Members and Administrators (Stage 3)

## Scope

This Stage 3 implementation connects Telware's existing native Members and Add Members pages to ZenoraChat's live PHP API. It also adds a dedicated Administrators and Admin Rights screen. The native Telware navigation and visual system are preserved; no WebView, fake membership state, or local-only authorization is introduced.

## Member list

- GET `room_members_list.php` supplies live member rows, online/admin/owner labels, totals, server filters and keyset pagination.
- Search is debounced and page requests are generation-guarded so stale results cannot overwrite a newer query or filter.
- The Members screen exposes Add Members, Administrators and Invite Links only when the corresponding server capability is present. Invite link management remains owner/site-admin only because `room_invites.php` currently checks `room_user_can_manage()`.
- Member profile navigation preserves the room id for presence context.

## Add Members

- GET `room_add_members_search.php` supplies the privacy-filtered contacts/all-users candidates. The all-users scope requires at least two search characters.
- POST `room_add_members.php` accepts up to 50 user ids and remains authoritative for privacy, block, ban and membership checks.
- The native selection limit matches the server's 50-user limit. No old Telware global-search or socket-driven add-members operation is used.

## Administrators

- GET `room_admins_list.php` returns the current admins and eligible member candidates only when the actor has `my_permissions.can_manage_admins`.
- POST `room_admins_update.php` is used for add/update/remove and is submitted through the shared cookie + CSRF transport.
- The Admin Rights form only exposes server-backed fields: `can_manage_info`, `can_ban`, `can_mute` (groups), `can_delete_messages`, `can_pin_messages`, `can_post_messages` / `can_edit_messages` (channels), `can_invite_users`, and `can_manage_admins`.
- A delegated administrator cannot edit a right that has not been delegated to them. The server independently rejects privilege escalation. Room owners and site administrators are not editable targets.
- After saving, the client reads the canonical admin list and checks the requested rights and title before returning success to the user.

## Moderation

- POST `room_member_moderate.php` performs `ban`, `unban`, `mute` and `unmute`.
- GET `room_banned_list.php` loads removed users. Unbanning lifts the ban but does not automatically re-add the person.
- Muting is exposed only for groups and only when the actor has `can_mute`; ban actions require `can_ban`. Owner/site-admin targets are immutable; delegated administrators cannot moderate equal/higher administrators.
- The server's moderation-enabled flag and authorization checks remain authoritative.

## Stage 0–2 audit / compatibility

- Fixed the mobile Change Info capability reader to consume `my_permissions.can_manage_info`, not only a root-level field. The independent Web branch `fix/zenora-admin-change-info-permission-20261213` adds the idempotent database migration, admin list/write support, and both authorization checks in `room_profile_update.php`.
- `can_manage_info` does not grant visibility changes, invite-link ownership or group default-permission changes. These continue to require `can_manage`.
- Stage 0 session/cookie persistence and the shared CSRF transport from `a74a5d5` are retained.
- Stage 2's username check, in-flight request invalidation, locked save and canonical re-fetch, plus invite bearer-token validation, are retained.
- The existing separate group-default-permissions page (earlier Stage 3 deliverable) remains unchanged; this document specifies the Members/Admins sub-stage.

## Deployment prerequisite

The mobile application can call the admin endpoints against the current Web backend, but delegated Change Info requires deploying the Web branch `fix/zenora-admin-change-info-permission-20261213` first. Until that branch is deployed, the existing production API will not return or enforce the new permission.

## Runtime configuration

The Android app remains configured for `https://miladalizadw.ir/telegram/api/` and `https://miladalizadw.ir/telegram/`. All management writes go through `ZenoraApiClient.postRoomManagementForm` so PHP cookies, CSRF refresh and the one-time 419 retry remain centralized.

- Dismiss Admin is hidden for delegated actors when the target holds any permission the actor does not hold; the server's permission-escalation guard remains authoritative.
