# ZenoraChat — Delegated Change Group/Channel Info (Stage 1)

## Scope

This stage adds a separately delegable `can_manage_info` right for ordinary group and channel administrators. It uses Telware's existing Administrators and Admin Rights screens. No new route, page, WebView, or replacement UI is introduced.

The existing permission control remains labeled **Change Group Info** or **Change Channel Info** according to the room type. It covers the room name, description, and profile photo only.

## Authorization contract

- The mobile client reads the acting administrator's capability only from `room_admins_list.php` → `my_permissions.can_manage_info`.
- A delegated actor can edit that switch only when the server returned `can_manage_info=1`; `can_manage_admins` alone does not imply Change Info.
- Owner/site-super access remains available. Owner and site-administrator records remain immutable targets in the delegated admin editor.
- The API remains authoritative for permission escalation and re-checks authorization when the profile update is committed.

## Explicitly excluded from delegated Change Info

`can_manage_info` does not grant permission to change the public username, public/private visibility, group default permissions, invite-link ownership, or membership policy. Those actions continue to require their existing higher-level authorization.

## Backend deployment prerequisite

Deploy Web branch `fix/zenora-admin-change-info-permission-20261213` to the ZenoraChat web/API upload at `/telegram` before relying on this mobile permission. That branch adds the idempotent `can_manage_info` schema support, returns the field in administrator snapshots, accepts it in administrator updates, and checks it in `room_profile_update.php`.

Without that backend version, the mobile app cannot safely create or enforce this independent permission. The APK release notes repeat this deployment prerequisite.

## Validation

- Repository-level tests cover nested permission snapshots, denied access when the permission is absent, owner/site-super override, and protection from dismissing a stronger administrator.
- The release workflow checks that the existing UI, repository transport, and regression test remain connected before creating the arm64-v8a APK.
