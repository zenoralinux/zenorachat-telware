# Zenora Telegram-style message reactions — Stage 5

## Scope

Stage 5 polishes the existing Telware reaction implementation without replacing the Telware chat UI or introducing a new management page.

## Message bubble reaction chips

- Reaction chips are rendered in the same decorated message container, after the message/media surface and before the bubble closes.
- A message with no reactions does not reserve an empty reaction row.
- Chips use a compact 24 px minimum height, smaller emoji/count typography and tighter spacing.
- The permanent add-reaction button is removed from the message row. The quick-reaction capsule is the entry point for adding another reaction.
- Existing reaction ordering, optimistic updates, privacy handling, animated count changes and reaction details remain intact.
- The three-avatar stack is reduced to fit the smaller chip.

## Context menu and quick-reaction capsule

- The message action overlay is anchored using the render box inside the actual message bubble, not the outer message-list tile.
- The capsule is always above the action menu. They are treated as one vertical group with a fixed 8 px gap.
- Near the top or bottom edge, the complete group moves to the available side; the capsule is never independently moved below the menu.
- Menu height is calculated from available room and becomes scrollable on compact screens.
- The scrim fades in; the capsule uses a short scale/pop transition; the action menu uses a subtle scale and vertical slide. Dismissal and actions run the reverse transition before invoking their callbacks.
- Edge geometry is covered for messages near the top, center and bottom of the viewport.

## Group and channel management

- The existing room management screen exposes a Reactions row for both groups and channels. The same in-place bottom sheet is used; no additional navigation page is created.
- Administrators can enable/disable reactions and choose either all emojis or a custom set of up to 64.
- Custom selections use the existing emoji_picker_flutter package; selected emojis can be removed before saving.
- Empty allowlist means “all supported emojis”, matching the server policy contract. The sheet prevents accidentally saving an empty custom selection.
- The client reads a fresh room profile immediately before opening the sheet and verifies the server's normalized allowlist and enabled flag after saving.
- On successful save, an in-process revision signal invalidates any in-flight and cached policy in an already-open chat; the active chat fetches the latest room profile again.

## Backend contract

The Web profile endpoint already returns reaction_emoji_allowlist, and the existing room_chat_permissions_update.php endpoint already validates and persists the allowlist for groups. The endpoint previously rejected channels with ONLY_GROUP_SUPPORTED.

The minimal API change is maintained separately in Web branch:

- fix/zenora-channel-reaction-settings-api-20261214

It allows a channel administrator to update only allow_reactions and reaction_emoji_allowlist. Other group-only permission keys remain rejected for channels. Deploy this Web branch to /telegram before expecting channel reaction-setting writes to succeed. Group settings use the existing endpoint and require no Web UI change.

## Regression coverage

- test/features/chat/reactions/reaction_context_menu_layout_test.dart
  - capsule above menu in both placements;
  - whole group moves below a message near the top and above a message near the bottom;
  - Copy remains hidden for non-copyable messages;
  - outside dismissal runs after the reverse animation.
- test/features/groups/zenora_reaction_settings_sheet_test.dart
  - all-emojis mode persists an empty allowlist;
  - selected mode cannot save an empty custom allowlist.
- test/features/groups/zenora_room_profile_repository_test.dart
  - JSON/list allowlist parsing, deduplication, malformed data fail-closed and enabled-state parsing.

The CI release job validates the required integration points and builds an Android arm64-v8a APK. A physical-device visual pass is still required to certify pixel-level parity; widget tests validate layout relationships and behavior rather than screenshots from a real Android device.
