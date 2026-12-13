# Zenora room management — Stage 0 contract

This document records the Web contract used by the Telware native management
screen. The PHP API is authoritative; the Flutter checks below only decide
which controls should be shown. Every write must still be rejected by the
server when the caller lacks permission.

## Profile response

GET room_profile_get.php?room_id={id} returns the room object under room.
ZenoraApiClient.fetchRoomProfile unwraps that object before it reaches
ZenoraRoomProfileRepository.

Fields used by the native profile screen:

- id, type, name, avatar_path, bio
- visibility, chat_id
- member_count
- can_manage, can_manage_info
- my_permissions
- chat_permissions

member_count must always be rendered from the server payload. The UI must not
use fixed demo counts.

## Capability matrix

| Capability | Web payload / server contract | Native use |
|---|---|---|
| Edit name, bio, avatar | can_manage or my_permissions.can_manage_info; room_profile_update.php enforces either capability on the Web Change Info branch | Open the profile editor only when the server grants write access |
| Full room management | can_manage | Keep owner/site-admin-only operations separate |
| Public/private visibility | can_manage; room_visibility_update.php calls room_user_can_manage() | Do not infer this from Change Info |
| Default group permissions | can_manage, room type must be group; room_chat_permissions_update.php rejects channels | Show only for groups and full managers |
| Manage administrators | my_permissions.can_manage_admins; room_admins_list.php / room_admins_update.php | Independent delegated capability |
| Add members | my_permissions.is_super, membership state, can_invite_users, and group chat_permissions.allow_member_add | Reuse canAddMembers; do not infer from being a room admin |
| Members count | member_count | Use a live count only |

The Web Change Info branch returns my_permissions.can_manage_info, includes the
right in room_admins_list.php / room_admins_update.php, and enforces it in both
the initial and in-transaction authorization checks of room_profile_update.php.
The native adapter reads this nested field; it does not infer a grant from the
local account or a stale chat-list snapshot. The Web branch must be deployed
before delegated Change Info becomes available in production.

## Existing endpoints used by Stage 1

| Operation | Endpoint | Contract |
|---|---|---|
| Read profile and capabilities | GET room_profile_get.php | No schema change |
| Save name, bio, avatar | POST room_profile_update.php | Existing fields: room_id, name, chat_id, bio, optional multipart avatar |
| Change visibility | POST room_visibility_update.php | Existing fields: room_id, visibility, chat_id |
| Change group send policy | POST room_chat_permissions_update.php | Existing room_id and allow_messages; group only |
| Refresh local chat list | Existing getUserChats() native refresh | No API change |

The native client uses the existing PHP cookie session and CSRF flow in
ZenoraApiClient. Cookie headers and Set-Cookie responses are accepted only for
the configured Zenora API/Web origin. If the Hive box is not open yet, session
restoration remains retryable instead of permanently marking an empty session
as loaded. Logout also defers persistent cookie/CSRF deletion until Hive is
available.

All room-management POST requests (profile, visibility, group permissions and
invite-link mutations) share one CSRF transport. HTTP 419 triggers one token
refresh and one retry; all other errors are returned without blind retries.

The Web Change Info branch returns and enforces
`my_permissions.can_manage_info`. Delegated Change Info covers the room name,
description and photo only; the backend preserves the current public username
for delegated administrators. Changing visibility or the public username,
invite-link ownership, and default group permissions still requires full
`can_manage`. Deploy Web branch
`fix/zenora-admin-change-info-permission-20261213` before enabling delegated
Change Info in production.

Stage 1 does not introduce new endpoints, tables, columns, or migrations.

## UI boundaries for Stage 1

- The page follows Telegram Android's edit screen hierarchy: top app bar with
  Save only when dirty, avatar/name area, multiline description, then grouped
  management rows.
- The existing Members destination is preserved and is not redesigned in this
  stage. Its displayed count comes from member_count, not a literal.
- Group Type and Who Can Post remain available only to can_manage users.
  Public-to-private remains supported. Private-to-public is not offered from
  this page because the private profile response intentionally hides the
  public username; the username editor belongs to Stage 2.
- Dummy Reactions, Permissions and Invite Links rows are removed until their
  dedicated screens are implemented. They must not navigate to unrelated
  privacy pages.
- Channel message-permission controls are not shown because the current
  room_chat_permissions_update.php contract is group-only.

## Manual acceptance matrix

1. Owner / main site administrator: can open and save profile; can see the
   current Group Type and group Who Can Post controls.
2. Delegated Change Info administrator: can save profile fields only after the
   Web Change Info branch is deployed; cannot change visibility or default
   group permissions without the separate can_manage capability.
3. Delegated Manage Admins administrator: does not automatically receive
   Change Info or full room management.
4. Delegated Invite Users administrator: does not automatically receive
   Change Info or full room management; Add Members follows the invite policy.
5. Channel manager: does not see group-only Who Can Post controls.
6. Read-only member: cannot open the profile editor.
7. Save with no changes: no network write is sent.
8. Save after profile change: success refreshes the profile and native chat list;
   a network error leaves the editor open with a retryable message.
