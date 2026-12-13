# ZenoraChat group permissions — Stage 3

## Scope

Stage 3 replaces the inline **Who can post** switch with a dedicated Telegram-style **Permissions** page for groups. The Members page, administrator editor, channel settings and the Stage 2 Public / Private / Invite Links flow remain unchanged.

## Navigation and access

- Edit Group > Group Settings > Permissions opens `/group-permissions`.
- The page is group-only. Channels cannot open this page.
- The authoritative room profile is loaded before any controls are shown.
- Editing is allowed only when `can_manage=1`, matching the current Web endpoint's owner / main-site-admin rule. Delegated Change Info and Manage Admins permissions do not imply default member-permission management.
- Returning after a successful save refreshes the parent editor's room snapshot without overwriting unsaved name, description or photo drafts.

## Permissions exposed

The UI exposes only flags already returned by `room_profile_get.php`, accepted by `room_chat_permissions_update.php`, persisted in `room_meta`, and enforced by the corresponding Web API paths:

| UI label | Web field | Behavior |
|---|---|---|
| Send Messages | `allow_messages` | Controls regular member message sending |
| Send Photos | `allow_photos` | Controls photo/image uploads |
| Send Videos | `allow_videos` | Controls video uploads |
| Send Voice Messages | `allow_voice` | Controls voice messages |
| Send Video Messages | `allow_video_notes` | Controls round video messages |
| Send Music | `allow_music` | Controls audio/music uploads |
| Send Stickers | `allow_stickers` | Controls sticker messages |
| Send GIFs | `allow_gifs` | Controls GIF messages |
| Send Reactions | `allow_reactions` | Controls message reactions |
| Forward Messages | `allow_forwards` | Controls forwarding into the target group |
| Add Members | `allow_member_add` | Controls regular members adding people |

Each media capability is independently editable. The page does not combine flags whose server state may differ.

## Save and state behavior

- Initial values come from the live `chat_permissions` object; missing legacy values use the same permissive defaults as the Web API.
- Switches are staged locally. **Done** appears only while at least one value is dirty.
- Save sends only changed keys through the existing cookie-session and CSRF-protected `room_chat_permissions_update.php` endpoint.
- The server response is validated against every submitted key before the page returns success.
- A failed request reloads the authoritative profile so partially completed transport operations cannot leave stale values presented as saved.
- The editor's regular profile save no longer writes permission values; profile fields and member permissions have independent save lifecycles.

## Deliberate API boundaries

This page does not invent controls for polls, embedded links, member pinning, or regular-member Change Info because the current Zenora group-permission contract does not expose and enforce those as member-default flags. Those capabilities must be implemented end-to-end before being presented as active switches. Administrator rights such as Change Info and Pin Messages remain managed in the separate administrator-permissions flow.

## Acceptance checks

1. An owner / main site administrator sees the Permissions row on a group editor; a channel does not.
2. Opening the row loads current server values and renders the individual permissions.
3. A non-owner, delegated Change Info admin or Manage Admins admin cannot edit default member permissions.
4. Changing one setting sends only that changed flag and does not rewrite other media flags.
5. Done is hidden when no values changed and disabled while a save is in progress.
6. A successful response is validated and the parent room snapshot is refreshed.
7. A failed save reloads the server snapshot and leaves the user able to retry.
8. Unsaved room name, description and photo drafts remain intact after returning from Permissions.
9. Existing Members navigation and Stage 2 room-type / invite-link screens remain unchanged.
