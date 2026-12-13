# ZenoraChat — Recent Actions / Admin Log (Stage 6)

## Scope

Stage 6 adds the Telegram-style Recent Actions page to the existing native Telware group/channel management flow. It uses the two already implemented Zenora Web read endpoints and does not create an alternate activity store or client-generated audit events.

## Entry point and access

- Members management shows Recent Actions only when the room profile grants the actor effective room-admin access.
- Site administrators use the existing server-side super-user policy.
- Delegated room admins must still be current room members.
- The client checks the same profile permission snapshot before showing the entry, but both activity endpoints repeat authorization on the server. A hidden menu item is not treated as a security boundary.

## API contract

- GET api/room_activity_list.php reads the activity log for one room.
- GET api/room_activity_filters.php supplies the admin/actor choices for the filter sheet.
- The list endpoint accepts room_id, limit (1–50), before_id, q, event_types and actor_ids.
- The first page is returned in chronological order (oldest at top, newest at bottom). Older pages use the before_id cursor and are prepended without losing the visible scroll position.
- An empty event/actor selection is encoded as none, not an omitted query parameter. An omitted parameter means all.
- The Web API enforces a 48-hour retention window and returns the retention value in the response. The app displays that limit rather than implying an unlimited audit archive.

## UI behavior

- Recent Actions is a dedicated native page within Members management.
- Timeline entries show actor avatar/name, action type, time, target member when available, summary, before/after fields and stored message snapshots.
- Event filters are grouped into Members, Administrators, Group/Channel Settings and Messages.
- The filter sheet supports actor filtering using the live actor list returned by the API.
- Search is debounced; pull-to-refresh reloads the newest page; the page polls the latest activity every 20 seconds while open.
- Older actions are loaded when the user scrolls to the top. New activity is appended without jumping the user's scroll position unless they are already at the bottom.
- Empty, loading, network-error and forbidden states are explicit. Polling failures are silent and can be retried by refresh.
- The existing Telware theme, avatar cache, routing and chat UI are reused; no WebView or new global navigation is introduced.

## Event coverage

The client filters the event types already defined by room_activity_event_types():

- Membership: joined, left, removed, banned, unbanned, muted and unmuted.
- Administrators: added, removed and updated.
- Room settings: title, description, public username, photo and group-permission changes.
- Messages: edited, deleted, pinned and unpinned.

Unknown future event types remain visible with a generic action label rather than crashing the page.

## Deployment prerequisite

The endpoints api/room_activity_list.php, api/room_activity_filters.php and their shared lib/room_activity.php implementation are present in Web branch fix/zenora-admin-change-info-permission-20261213; they are not present on the Web repository's main branch at this revision. Deploy the companion Web API branch (or merge those existing files into the live Web deployment) before enabling this Android Release in production. Without that backend deployment, the native page will correctly show a request error rather than fabricate an empty audit log.

Companion Web branch:
https://github.com/zenoralinux/zenorachat/tree/fix/zenora-admin-change-info-permission-20261213

## Acceptance checks

1. A room owner/site admin or active room admin sees Recent Actions from Members management.
2. A normal group member does not see the menu item; direct API requests are still rejected by the server.
3. The first page orders activity from older to newer and scrolls to the newest entry.
4. Scrolling to the top loads older items without moving the currently visible entry.
5. Event and admin filters use the server's allowed types and actor IDs.
6. Empty filter sets are distinct from no filters.
7. Search, refresh and periodic updates keep the selected filters.
8. Change events display before/after data and message events display the stored snapshot when available.
9. Only the API's 48-hour retention window is presented.
10. No legacy Telware events are used as a fallback for Zenora audit records.
