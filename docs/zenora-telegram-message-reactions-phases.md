# ZenoraChat message and channel-post reactions

This implementation follows the existing Zenora Web contract. It does not add or change PHP endpoints, database columns, or request fields.

## Delivery stages

1. **API and state foundation** — typed reaction aggregates, transient message state, session/CSRF-authenticated calls to message_react.php and message_reaction_details.php, one-reaction-per-user optimistic updates, request serialization and rollback on failure.
2. **Telegram-like message UI** — reaction chips and counts below message bubbles/posts, current-user highlight, quick reactions in the message action overlay, ❤️ double-tap, and the full emoji picker. The picker follows the room's existing allow_reactions and reaction_emoji_allowlist values from room_profile_get.php.
3. **Details and privacy** — the reaction details sheet uses the existing cursor-based details API, filters by emoji, loads more users, and opens profiles. The API's identities_hidden response is respected; channel posts and channel-mirror messages show counts but do not reveal reactor identities or avatar previews.
4. **Live synchronization and verification** — the existing messages_fetch.php polling response carries update-only reaction rows. Telware applies those aggregates to existing message state without reloading message history. Model/policy tests and the Flutter CI workflow validate this integration.

## Existing server contract

- POST api/message_react.php: message_id, emoji, and the session CSRF token. Sending the current emoji removes it; sending another changes the user's existing reaction.
- GET api/message_reaction_details.php: message_id, optional emoji, limit (1–50), and an opaque cursor.
- GET api/room_profile_get.php: provides chat_permissions.allow_reactions and reaction_emoji_allowlist for groups/channels.
- Empty allowlist means all emojis. Room owners, site admins, and room admins retain the Web behavior of bypassing a custom allowlist; every write is still validated by the server.
- Channel posts and linked channel-mirror messages keep reactor identity private according to the response from the existing details endpoint.

The Flutter reaction fields are transient and are not added to the existing Hive adapter schema.
